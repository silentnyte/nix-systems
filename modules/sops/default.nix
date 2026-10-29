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
  systemSecretsFile = "${secretsDir}/systems/secrets-${systemInfo.systemName}.yaml";

  sopsFiles =
    ["${secretsDir}/secrets-common.yaml"]
    ++ map (f: "${secretsDir}/${f}") cfg.sopsFiles
    ++ optional (builtins.pathExists systemSecretsFile) systemSecretsFile;

  # Read encrypted secrets from a sops YAML file, flatten nested keys (e.g. "a/b/c"),
  # and register each key with default group-read permissions for rootless Podman.
  /*
   Flatten and extract all nested keys, e.g
  a:
    b:
      c: 1
  d: 2
  => ["a/b/c", "d"]
  */
  getSecretCfg = sopsFile:
    removeAttrs (myLib.readYAML sopsFile) ["sops"]
    |> myLib.flattenAttrs "" "/"
    |> map (k:
      nameValuePair k {
        inherit sopsFile;
        owner = mkDefault config.users.users.admin.name;
        group = mkDefault config.users.users.admin.group;
        mode = mkDefault "0440";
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
      description = "Additional sops YAML filenames under nix-private/secrets to decrypt on this host.";
    };
  };

  config = mkIf cfg.enable {
    sops = {
      defaultSopsFile = "${secretsDir}/secrets-common.yaml";
      defaultSopsFormat = "yaml";
      age = {
        keyFile = null;
        sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
      };
      gnupg.sshKeyPaths = [];
      secrets = mergeAttrsList (map getSecretCfg sopsFiles);
    };
  };
}
