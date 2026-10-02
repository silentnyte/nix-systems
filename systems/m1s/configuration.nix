{
  pkgs,
  lib,
  systemInfo,
  # systemsConfig,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
  ];

  # ODROID-M1S specific hardware config
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.supportedFilesystems = lib.mkForce ["vfat" "ext4" "btrfs"];
  boot.kernelParams = [
    # "debug"
    "console=ttyS2,1500000"
    "console=tty0"
    "drm.edid_firmware=HDMI-A-1:edid/1920x1080.bin"
    "video=HDMI-A-1:1920x1080@60"
  ];
  boot.initrd.availableKernelModules = [
    "nvme"
    "nvme-core"
    "phy-rockchip-naneng-combphy"
  ];
  boot.initrd.kernelModules = [
    "phy-rockchip-inno-hdmi"
    "rockchipdrm"
    "panfrost"
  ];

  hardware.deviceTree.enable = true;
  hardware.deviceTree.name = "rockchip/rk3566-odroid-m1s.dtb";

  # Disable standard EFI bootloaders to avoid conflicts
  boot.loader.grub.enable = lib.mkForce false;
  boot.loader.systemd-boot.enable = lib.mkForce false;

  # Enable generic extlinux.conf generation, which U-Boot supports natively
  boot.loader.generic-extlinux-compatible.enable = lib.mkDefault true;

  # Enable unprivileged ports for use with containers
  boot.kernel.sysctl = {
    "net.ipv4.ip_unprivileged_port_start" = 0;
    "net.ipv4.ip_forward" = 1;
    "vm.overcommit_memory" = 1;
  };

  zramSwap = {
    enable = true;
    memoryPercent = 40;
    algorithm = "zstd";
  };

  # CONFIG: Enable NixOS System Modules
  nsModules = lib.mkMerge [
    (lib.myLib.enableModules [
      # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
      # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
      # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
      "nsBluetooth"
      "nsBtrbkSnapshots"
      "nsNodeExporter"
      "nsOomd"
      "nsPersistence"
      "nsPodman"
      # "nsRestic"
      "nsTailscale"
      "nsVscodeServer"
    ])
    {
      nsPodman.enableBtrfs = true;
      nsPersistence.extraDirectories = [
        "/etc/NetworkManager/system-connections"
      ];
      nsTailscale = {
        loginServer = "https://hs.${systemInfo.domain}";
        trusted = false;
        allowedTCPPorts = [443];
        allowedUDPPorts = [];
        extraUpFlags = ["--accept-dns=false"];
      };
    }
  ];

  # Permissions Fix for Podman on Btrfs
  # This ensures Btrfs can delete subvolumes without sudo
  services.btrfs.autoScrub.enable = true;

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = "192.0.2.10";
    nameservers = [
      systemInfo.hostIP
      "1.1.1.1" # FIXME: Fallback DNS to avoid deadlocks when blocky is down/restarting
    ];

    resolvconf.extraOptions = ["timeout:2"];

    # hosts = {
    #   "${systemsConfig.vps.hostIP}" = ["hs.${systemInfo.domain}"];
    # };

    interfaces.end0 = {
      useDHCP = true;

      # Optional: Static IP configuration
      # ipv4.addresses = [
      #   {
      #     address = systemInfo.hostIP;
      #     prefixLength = 24;
      #   }
      # ];
    };

    # CONFIG: NixOS System Firewall Configuration
    firewall = {
      enable = true;
      allowedTCPPorts = [
        53
        80
        443
        2222
      ];
      allowedUDPPorts = [53];
    };

    networkmanager.enable = false;
  };

  # FIXME(blocky): This is required to force podman to use local ip for DNS
  networking.dhcpcd.extraConfig = "nohook resolv.conf";

  # List services that you want to enable:

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    curl
    gitMinimal
    jq
    # nodejs
    # python3 # for ansible and scripting
    wget

    btrfs-progs
  ];

  # Base user attributes are generated from systems/system-users.nix via systems/users-module.nix.
  # Only host-specific overrides are set here.
  # users.users

  # FIXME(garbage-collection): Enable automatic garbage collection
  # Optional: Enable automatic garbage collection
  # nix.gc = {
  #   automatic = true;
  #   dates = "weekly";
  #   options = "--delete-older-than 30d";
  # };

  # nix.settings.auto-optimise-store = true;

  # FIXME(auto-upgrade): Enable automatic system upgrades
  # Optional: Enable automatic system upgrades
  # system.autoUpgrade = {
  #   enable = true;
  #   allowReboot = false;
  # };

  # Disable man-db index cache generation to avoid `mandb: whatis parse for ... failed`
  # warnings and significantly speed up system rebuilds on ARM (ODROID-M1S).
  documentation.man.generateCaches = false;
}
