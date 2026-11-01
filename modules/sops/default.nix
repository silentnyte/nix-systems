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
  oidcDefaultFile = "${secretsDir}/apps-vops/oidc-default.yaml";
  rootSecretsFile = "${secretsDir}/systems-root/system-${systemInfo.systemName}.yaml";
  vopsHostSecretsFile = "${secretsDir}/apps-vops/apps-${systemInfo.systemName}.yaml";

  sopsFiles = unique (
    optional (pathExists commonAppsFile) commonAppsFile
    ++ optional (pathExists oidcDefaultFile) oidcDefaultFile
    ++ optional (pathExists rootSecretsFile) rootSecretsFile
    ++ optional (pathExists vopsHostSecretsFile) vopsHostSecretsFile
    ++ map (f: "${secretsDir}/${f}") cfg.sopsFiles
  );

  # Determine ownership dynamically based on directory location:
  # - files under systems-root/ belong strictly to root (0400 root:root)
  # - files under apps-vops/ belong to the container user vops (0400 vops:users)
  getSecretCfg = sopsFile: let
    isSystem = hasPrefix "${secretsDir}/systems-root/" sopsFile;
  in
    removeAttrs (myLib.readYAML sopsFile) ["sops"]
    |> myLib.flattenAttrs "" "/"
    |> map (k:
      nameValuePair k {
        inherit sopsFile;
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
      defaultSopsFile = mkIf (pathExists commonAppsFile) (mkDefault commonAppsFile);
      defaultSopsFormat = "yaml";
      age = {
        keyFile = null;
        sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
      };
      gnupg.sshKeyPaths = [];
      secrets = foldl recursiveUpdate {} (map getSecretCfg sopsFiles);
    };
  };
}
