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
    iotSubnet = "10.0.20";
    gatewayIPv6 = "fd00:0000:0001:1::1";
    ulaPrefix = "fd00:0000:0001";
    wgSubnet = "10.0.100";
    internalCIDRs = [
      "10.0.1.0/24"
      "fd00:0000:0001:1::/64"
    ];
    trustedSiteCIDRs = [
      "10.0.0.0/16"
      "fd00:0000:0001::/48"
    ];
    reverseDnsZones = [
      "0.10.in-addr.arpa"
    ];
  };

  rawSystems = {
    m1s =
      defaultSystem
      // {
        system = "aarch64-linux";
        hostIP = "10.0.1.11";
        hostIPv6 = "fd00:0000:0001:1::11";
        iotIP = "10.0.20.11";
        iotMACAddress = "02:00:00:00:00:11";
        containerSubnet = "10.0.11";
        tsIP = "100.64.0.11";
        wgIP = "10.0.100.11";
        wgPublicKey = "";
        trustedProxies = [
          "10.0.1.0/24"
          "10.0.100.0/24"
        ];
        subdomain = "m1s";
        sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEKeiVPJ7pynO8/2zDecwuF/v0yAk/ccSdbhfod9vJ/e root@m1s";
        borgPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFmITr7fJcD5rLs0iZ9p+vGbzSoh6jAGg6M0+oXJQr62 borg@example";
      };

    nixvm =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "10.0.1.12";
        hostIPv6 = "fd00:0000:0001:1::12";
        containerSubnet = "10.0.12";
        tsIP = "100.64.0.12";
        wgIP = "10.0.100.12";
        wgPublicKey = "";
        subdomain = "nixvm";
        sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILES7qPcTCOSQTx5KSud65cXXTXVqasMoWhZfib6VQf3 root@nixvm";
        borgPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFmITr7fJcD5rLs0iZ9p+vGbzSoh6jAGg6M0+oXJQr62 borg@example";
      };

    vps =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "10.0.1.13";
        hostIPv6 = "fd00:0000:0001:1::13";
        containerSubnet = "10.0.13";
        tsIP = "100.64.0.13";
        wgIP = "10.0.100.13";
        subdomain = "vps";
        sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFGxnSjxS4GsIyMXiAJvy63BfYNk9Dn8eCaRmAd04pcY root@vps";
        borgPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFmITr7fJcD5rLs0iZ9p+vGbzSoh6jAGg6M0+oXJQr62 borg@example";
        nixPublicSigningKey = "wsl-builder-1:qjVDYh5n8+RP505+/54Np9RfT4MQN67wmVbChF/k6Nc=";
      };

    wsl =
      defaultSystem
      // {
        system = "x86_64-linux";
        hostIP = "127.0.0.1";
        hostIPv6 = "::1";
        containerSubnet = "10.0.100";
        tsIP = "100.64.0.100";
        wgIP = "10.0.100.100";
        subdomain = "wsl";
        sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG0RkeRx0Wd2wVtCJcOfx1Z8jaUg0+kqGkskeQEKvgcY root@wsl";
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
