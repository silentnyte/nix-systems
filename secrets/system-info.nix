# CONFIG: NixOS System Configurations
{
  lib,
  usersInfo,
  ...
}: let
  defaultSystem = {
    users = [
      "admin"
      "vops"
    ];
    homeRootDir = "/home";
    persistStateDir = "/persist/state";
    persistStorageDir = "/persist/storage";
    persistMediaDir = "/persist/storage/media";
    persistBackupDir = "/persist/storage/backup";
    adminUser = usersInfo.admin;
    domain = "example.com";
  };

  rawSystems = {
    nixos-pveVM =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "192.0.2.10";
        subdomain = "pvevm";
        borgPublicKey = "";
      };

    vps =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "192.0.2.10";
        subdomain = "vps";
        borgPublicKey = "";
      };

    wsl =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "127.0.0.1";
        subdomain = "wsl";
      };

    m1s =
      defaultSystem
      // {
        system = "aarch64-linux";
        hostIP = "192.0.2.10";
        subdomain = "m1s";
        borgPublicKey = "";
      };

    # rpi = defaultSystem // {
    #   system = "aarch64-linux";
    #   hostIP = "192.0.2.10";
    #   subdomain = "rpi";
    # };

    # nixos-pc = defaultSystem // {
    #   system = "x86_64-linux";
    #   users = [
    #     "admin"
    #     "myuser"
    #   ];
    #   hostIP = "192.0.2.10";
    #   subdomain = "pc";
    # };
  };
in
  lib.mapAttrs (name: value:
    {
      systemName = name;
      hostName = name;
    }
    // value)
  rawSystems
