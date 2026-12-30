{
  config,
  lib,
  osConfig ? {},
  hmUser ? {},
  ...
}: {
  options.sops = lib.mkOption {
    type = lib.types.attrs;
    default = osConfig.sops or {};
    readOnly = true;
    description = "Read-only passthrough of system-level sops-nix configuration (secrets and templates).";
  };

  config = {
    home.stateVersion = "26.11";
    home.file.".ssh/id_ed25519.pub" = lib.mkIf (hmUser ? sshPublicKey && hmUser.sshPublicKey != "") {
      text = "${hmUser.sshPublicKey}\n";
    };

    # Hub defaults for standalone hm-modules options
    hmModules = {
      hmGit = {
        userName = lib.mkIf (hmUser ? gitUsername || hmUser ? userName) (lib.mkDefault (hmUser.gitUsername or hmUser.userName));
        email = lib.mkIf (hmUser ? gitEmail || hmUser ? email) (lib.mkDefault (hmUser.gitEmail or hmUser.email));
        allowedSigners = lib.mkIf ((hmUser ? sshPublicKey && hmUser.sshPublicKey != "") && (hmUser ? gitEmail || hmUser ? email)) (
          let
            # Drop the trailing key comment so allowed_signers holds only principal, namespace, and key material.
            keyParts = lib.take 2 (lib.splitString " " hmUser.sshPublicKey);
            signerEmail = hmUser.gitEmail or hmUser.email;
          in
            lib.mkDefault ''${signerEmail} namespaces="git" ${lib.concatStringsSep " " keyParts}''
        );
      };
      hmPodman.enableService = lib.mkDefault (!(osConfig.nsModules.nsPodman.enable or false));
    };

    warnings =
      lib.optional (
        (osConfig.nsModules.nsPodman.enable or false)
        && (config.hmModules.hmPodman.enable or false)
        && (config.hmModules.hmPodman.enableService or false)
      )
      "hmModules.hmPodman.enableService is enabled while nsModules.nsPodman.enable is active on the host; Home Manager's services.podman will shadow NixOS's /etc/systemd/user/podman.{socket,service}.";
  };
}
