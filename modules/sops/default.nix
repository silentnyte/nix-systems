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

  # Pure-Nix SOPS YAML key extractor (avoids IFD from myLib.readYAML so cross-arch
  # eval like x86_64-linux checking aarch64-linux hosts works without a builder).
  readSopsKeys = sopsFile: let
    lines = splitString "\n" (builtins.readFile sopsFile);
    step = acc: line: let
      trimmed = trim line;
      m = builtins.match "^( *)([^:#\"'[:space:]]+):([[:space:]]*(.*))?$" line;
    in
      if acc.done || trimmed == "" || hasPrefix "#" trimmed || trimmed == "---"
      then acc
      else if line == "sops:" || hasPrefix "sops: " line
      then acc // {done = true;}
      else if m == null
      then throw "modules.sops: unsupported YAML syntax in ${toString sopsFile}: ${line}"
      else let
        indent = stringLength (elemAt m 0);
        key = elemAt m 1;
        val =
          if elemAt m 3 == null
          then ""
          else trim (elemAt m 3);
        parent = filter (p: p.indent < indent) acc.stack;
        path = map (p: p.key) parent ++ [key];
      in
        if val == ""
        then acc // {stack = parent ++ [{inherit indent key;}];}
        else if hasPrefix "ENC[" val
        then
          acc
          // {
            stack = parent;
            keys = acc.keys ++ [(concatStringsSep "/" path)];
          }
        else throw "modules.sops: expected ENC[...] or nested mapping in ${toString sopsFile} at key '${concatStringsSep "/" path}'";
  in
    (foldl' step {
        done = false;
        stack = [];
        keys = [];
      }
      lines)
    .keys;

  # Determine ownership dynamically based on directory location:
  # - files under systems-root/ belong strictly to root (0400 root:root)
  # - files under apps-vops/ belong to the container user vops (0400 vops:users)
  getSecretCfg = sopsFile: let
    isSystem = hasPrefix "${secretsDir}/systems-root/" sopsFile;
    isolatedFile = isolateSopsFile sopsFile;
  in
    readSopsKeys sopsFile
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
          optional ((config.nsModules.nsPersistence.enable or false) && (config.nsModules.nsPersistence.enableImpermanence or false))
          "${systemInfo.persistStateDir}/etc/ssh/ssh_host_ed25519_key"
          ++ ["/etc/ssh/ssh_host_ed25519_key"];
      };
      gnupg.sshKeyPaths = [];
      secrets = foldl recursiveUpdate {} (map getSecretCfg sopsFiles);
    };
  };
}
