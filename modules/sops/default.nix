{
  config,
  lib,
  inputs,
  systemInfo,
  ...
}:
with lib; let
  cfg = config.modules.sops;

  secretsDir = "${inputs.nix-private}/secrets";
  commonAppsFile = "${secretsDir}/apps-vops/apps-common.yaml";
  rootSecretsFile = "${secretsDir}/systems-root/system-${systemInfo.systemName}.yaml";
  vopsHostSecretsFile = "${secretsDir}/apps-vops/apps-${systemInfo.systemName}.yaml";

  sopsFiles = unique (
    optional (pathExists commonAppsFile) commonAppsFile
    ++ optional (pathExists rootSecretsFile) rootSecretsFile
    ++ optional (pathExists vopsHostSecretsFile) vopsHostSecretsFile
    ++ map (f: "${secretsDir}/${f}") cfg.sopsFiles
  );

  # Copy each secret file into its own standalone store path so sops-nix's
  # manifest does not pull the entire inputs.nix-private tree into host closures.
  isolateSopsFile = file:
    builtins.toFile (builtins.unsafeDiscardStringContext (baseNameOf file)) (builtins.readFile file);

  # Determine ownership dynamically based on directory location:
  # - files under systems-root/ belong strictly to root (0400 root:root)
  # - files under apps-vops/ belong to the container user vops (0400 vops:users)
  getSecretCfg = sopsFile: let
    isSystem = hasPrefix "${secretsDir}/systems-root/" sopsFile;
    isolatedFile = isolateSopsFile sopsFile;
  in
    removeAttrs (myLib.readYAML sopsFile) ["sops"]
    |> myLib.flattenAttrs "" "/"
    |> map (k:
      nameValuePair k {
        sopsFile = isolatedFile;
        owner =
          if isSystem
          then "root"
          else "vops";
        group =
          if isSystem
          then "root"
          else "users";
        mode = "0400";
      })
    |> listToAttrs;
in {
  imports = [
    inputs.sops-nix.nixosModules.sops
  ];

  options.modules.sops = {
    enable = mkOption {
      type = types.bool;
      default = true;
      description = "Enable system-level sops-nix secret decryption.";
    };

    sopsFiles = mkOption {
      type = types.listOf types.str;
      default = [];
      description = "Additional sops YAML file paths relative to nix-private/secrets to decrypt on this host.";
    };
  };

  config = mkIf cfg.enable {
    sops = {
      defaultSopsFile = mkIf (pathExists commonAppsFile) (mkDefault (isolateSopsFile commonAppsFile));
      defaultSopsFormat = "yaml";
      age = {
        keyFile = null;
        # Prefer persisted SSH host key so setupSecretsForUsers (neededForUsers) succeeds before impermanence bind-mounts /etc/ssh
        sshKeyPaths =
          optional (config.nsModules.nsPersistence.enable && config.nsModules.nsPersistence.enableImpermanence)
          "${systemInfo.persistStateDir}/etc/ssh/ssh_host_ed25519_key"
          ++ ["/etc/ssh/ssh_host_ed25519_key"];
      };
      gnupg.sshKeyPaths = [];
      secrets = foldl recursiveUpdate {} (map getSecretCfg sopsFiles);
    };
  };
}
