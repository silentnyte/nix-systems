{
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
  };
}
