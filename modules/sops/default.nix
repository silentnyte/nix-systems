{
  lib,
  pkgs,
  config,
  inputs,
  systemInfo,
  isHM,
  ...
}:
with lib; let
  cfg = config.modules.sops;

  # Owner config
  ownerConfig =
    if isHM
    then {}
    else {
      owner = config.users.users.admin.name;
      group = config.users.users.admin.group;
      mode = "0440";
    };

  # Read encrypted secrets from a sops YAML file and convert it into a Nix attribute set.
  #
  # Why: Standard sops-nix requires every single secret key to be manually declared in the Nix
  # configuration (e.g., `sops.secrets."user/password" = {}`). For clusters with many stacks and
  # secrets, this leads to extensive boilerplate.
  # By dynamically reading the YAML structure (using `remarshal` behind the scenes to convert it
  # to JSON, which Nix can parse natively), we can automatically extract all secret paths and
  # register them dynamically, keeping Nix files clean and DRY.
  readSecrets = file: removeAttrs (myLib.readYAML file) ["sops"];

  /*
   Flatten and extract all nested keys, e.g
  a:
    b:
      c: 1
  d: 2
  => ["a/b/c", "d"]
  */
  getSecretKeys = secrets: myLib.flattenAttrs "" "/" secrets;

  /*
   Map all keys to a default secret config. E.g.
  ["a/b/c", "d"] => { "a/b/c" = {owner = ...; group = ...;}; "d" = {owner = ...; group = ...;}; }
  */
  mapSecrets = secretKeys: defaultOwnerConfig:
    secretKeys
    |> map (k: let
      parts = lib.splitString "/" k;
      first = builtins.head parts;
      second =
        if builtins.length parts > 1
        then builtins.elemAt parts 1
        else "";
      ownerConfig =
        if (!isHM) && first == "users" && second != "" && builtins.elem second systemInfo.users
        then {
          owner = second;
          group = config.users.users.${second}.group;
          mode = "0400";
        }
        else defaultOwnerConfig;
    in {
      name = k;
      value = ownerConfig;
    })
    |> builtins.listToAttrs;

  getSecretCfg = sopsFile: ownerConfig:
    readSecrets sopsFile
    |> getSecretKeys
    |> (keys: mapSecrets keys ownerConfig)
    |> mapAttrs (_: v: v // {inherit sopsFile;});

  secretsDir = inputs.nix-private + "/secrets";

  systemSecretsFile = secretsDir + "/systems/secrets-${systemInfo.systemName}.yaml";

  systemExtraSopsFiles =
    (systemInfo.extraSopsFiles or [])
    |> map (f: secretsDir + "/${f}")
    |> filter builtins.pathExists;

  # Sops files
  sopsFiles =
    [
      (
        if isHM
        then secretsDir + "/secrets-common.yaml"
        else config.sops.defaultSopsFile
      )
    ]
    ++ systemExtraSopsFiles
    # Include system-specific secrets if they exist
    ++ optional (builtins.pathExists systemSecretsFile) systemSecretsFile
    ++ cfg.extraSopsFiles;

  fullCfg = sopsFiles |> map (f: getSecretCfg f ownerConfig) |> mergeAttrsList;
in {
  options =
    {
      modules.sops = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Enable sops-nix";
        };
        extraSopsFiles = mkOption {
          type = types.listOf types.path;
          default = [];
          description = "Path to extra sops files containing encrypted secrets";
        };
        keyType = mkOption {
          type = types.enum ["ssh" "keyFile"];
          default = "ssh";
          description = "Key source to decrypt secrets: 'ssh' (host SSH key) or 'keyFile' (age keys.txt). Defaults to 'ssh'.";
        };
        keyFile = mkOption {
          type = types.nullOr types.str;
          default = "${systemInfo.persistStateDir}/var/lib/sops-nix/keys.txt";
          description = "Path to the key file used to decrypt secrets when keyType is 'keyFile'.";
        };
        sshKeyPath = mkOption {
          type = types.str;
          default = "/etc/ssh/ssh_host_ed25519_key";
          description = "Path to the host SSH key used to decrypt secrets when keyType is 'ssh'.";
        };
      };
    }
    // optionalAttrs isHM {
      sops.secrets = mkOption {
        type = types.attrsOf (types.submodule {
          options.path = mkOption {
            type = types.str;
            description = "Path to the decrypted secret";
          };
        });
        default = {};
        description = "Sops secret paths available to Home Manager stacks";
      };
    };

  # System level runs sops-nix as root. Home Manager uses system-decrypted secrets.
  imports = optional (!isHM) inputs.sops-nix.nixosModules.sops;

  config = mkMerge (
    optional (!isHM) (
      mkIf cfg.enable {
        # NixOS system-level configuration: decrypt secrets using host key
        environment.systemPackages = [pkgs.sops];
        sops = {
          defaultSopsFile = secretsDir + "/secrets-common.yaml";
          defaultSopsFormat = "yaml";
          age = {
            keyFile =
              if cfg.keyType == "keyFile"
              then cfg.keyFile
              else null;
            sshKeyPaths =
              if cfg.keyType == "ssh"
              then [cfg.sshKeyPath]
              else [];
          };
          secrets = fullCfg;
          gnupg.sshKeyPaths = [];
        };
        systemd.tmpfiles.rules = optional (cfg.keyType == "keyFile" && cfg.keyFile != null) "z ${cfg.keyFile} 0640 root root -";
      }
    )
    ++ optional isHM (
      mkIf cfg.enable {
        # Home Manager configuration: point all secrets to /run/secrets/
        home.packages = [pkgs.sops];
        sops.secrets =
          fullCfg
          |> mapAttrs (k: _: {
            path = "/run/secrets/${k}";
          });
      }
    )
  );
}
