{
  lib,
  hmUser ? {},
  ...
}: {
  home.stateVersion = "25.11";
  # Deploying private keys is a security risk
  # sops.secrets = lib.mkIf config.modules.sops.enable {
  #   "users/${config.home.username}/id_ed25519".path = "${config.home.homeDirectory}/.ssh/id_ed25519";
  # };
  home.file.".ssh/id_ed25519.pub" = lib.mkIf (hmUser ? sshPublicKey && hmUser.sshPublicKey != "") {
    text = "${hmUser.sshPublicKey}\n";
  };
}
