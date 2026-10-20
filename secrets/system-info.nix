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
    gateway = "10.0.1.1";
    ipv4Prefix = "10.0";
    gatewayIPv6 = "fd00:0000:0001:1::1";
    ulaPrefix = "fd00:0000:0001";
    wgSubnet = "10.0.100";
  };

  rawSystems = {
    m1s =
      defaultSystem
      // {
        system = "aarch64-linux";
        hostIP = "10.0.1.11";
        hostIPv6 = "fd00:0000:0001:1::11";
        containerSubnet = "10.0.11";
        wgIP = "10.0.100.11";
        subdomain = "m1s";
        borgPublicKey = "";
      };

    nixos-pveVM =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "10.0.1.12";
        hostIPv6 = "fd00:0000:0001:1::12";
        containerSubnet = "10.0.12";
        wgIP = "10.0.100.12";
        subdomain = "pvevm";
        borgPublicKey = "";
      };

    vps =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "10.0.1.13";
        hostIPv6 = "fd00:0000:0001:1::13";
        containerSubnet = "10.0.13";
        wgIP = "10.0.100.13";
        subdomain = "vps";
        borgPublicKey = "";
      };

    wsl =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "127.0.0.1";
        hostIPv6 = "::1";
        containerSubnet = "10.0.100";
        wgIP = "10.0.100.100";
        subdomain = "wsl";
      };

    # rpi = defaultSystem // {
    #   system = "aarch64-linux";
    #   hostIP = "10.0.1.14";
    #   hostIPv6 = "fd00:0000:0001:1::14";
    #   containerSubnet = "10.0.14";
    #   wgIP = "10.0.100.14";
    #   subdomain = "rpi";
    # };

    # nixos-pc = defaultSystem // {
    #   system = "x86_64-linux";
    #   users = [
    #     "admin"
    #     "myuser"
    #   ];
    #   hostIP = "10.0.1.15";
    #   hostIPv6 = "fd00:0000:0001:1::15";
    #   containerSubnet = "10.0.15";
    #   wgIP = "10.0.100.15";
    #   subdomain = "pc";
    # };
  };
in
  lib.mapAttrs (
    name: value:
      {
        systemName = name;
        hostName = name;
      }
      // value
  )
  rawSystems
