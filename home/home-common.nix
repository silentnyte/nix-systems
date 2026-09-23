{
  config,
  lib,
  systemInfo,
  ...
}: {
  home.stateVersion = "25.11";
  home.homeDirectory = "${systemInfo.homeRootDir}/${config.home.username}";
  sops.secrets = lib.mkIf config.modules.sops.enable {
    "users/${config.home.username}/id_ed25519".path = "${config.home.homeDirectory}/.ssh/id_ed25519";
    "users/${config.home.username}/id_ed25519_pub".path = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";
  };
}
