{
  pkgs,
  lib,
  systemInfo,
  systemsConfig,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ./borgbackup.nix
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

  hardware.deviceTree = {
    enable = true;
    name = "rockchip/rk3566-odroid-m1s.dtb";
    # Match basename only (nixpkgs uses `find -name` + `cp --parents`); avoids copying ~152 MB of unused DTBs to /boot
    filter = "rk3566-odroid-m1s.dtb";
  };

  # Disable unneeded hardware daemons on headless server
  hardware.bluetooth.enable = false;

  # Disabled on headless server: HDMI console uses kernel DRM (rockchipdrm) without Mesa,
  # and no containers use host 3D/OpenCL (Immich ML -armnn requires vendor libmali.so + /dev/mali0,
  # not mainline Panfrost; future 3D containers bundle their own Mesa and only need /dev/dri/renderD128).
  # hardware.graphics = {
  #   enable = true;
  #   extraPackages = with pkgs; [
  #     mesa.opencl # Rusticl OpenCL on Panfrost
  #   ];
  # };

  services.pulseaudio.enable = false;

  # Disable standard EFI bootloaders to avoid conflicts
  boot.loader.grub.enable = lib.mkForce false;
  boot.loader.systemd-boot.enable = lib.mkForce false;

  # Enable generic extlinux.conf generation, which U-Boot supports natively
  boot.loader.generic-extlinux-compatible = {
    enable = lib.mkDefault true;
    configurationLimit = 3;
  };

  boot.kernel.sysctl = {
    # Memory overcommit required for Redis/Valkey (Authelia session cache) background saving
    "vm.overcommit_memory" = 1;
    # Zram-only swap tuning: disable HDD swap readahead and favor zram over dropping NVMe page cache
    "vm.swappiness" = 133;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
  };

  boot.tmp.cleanOnBoot = true;

  zramSwap = {
    enable = true;
    memoryPercent = 50;
    algorithm = "zstd";
  };

  # Cap journald size (/var/log/journal is persisted to NVMe via nsPersistence below)
  services.journald.settings.Journal = {
    SystemMaxUse = "250M";
    RuntimeMaxUse = "64M";
  };

  # Prevent local Nix builds from saturating 4x Cortex-A55 cores or starving DNS/auth services
  nix.settings = {
    max-jobs = 2;
    cores = 2;
  };

  # CONFIG: Sops Secret Files
  modules.sops.sopsFiles = [
    "apps-vops/apps-internal.yaml"
    "apps-vops/apps-apps.yaml"
    "apps-vops/apps-auth.yaml"
    "apps-vops/apps-forgejo.yaml"
    "apps-vops/apps-iot.yaml"
    "apps-vops/apps-passwords.yaml"

    "apps-vops/oidc-apps.yaml"
    "apps-vops/oidc-auth.yaml"
    "apps-vops/oidc-forgejo.yaml"
    "apps-vops/oidc-default.yaml"
    "apps-vops/oidc-edge.yaml"
    "apps-vops/oidc-observe.yaml"

    "apps-vops/oidc-m1s.yaml"
    "apps-vops/oidc-nixvm.yaml"
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsNodeExporter.enable = true;

    nsPersistence = {
      enable = true;
      extraDirectories = [
        "/etc/NetworkManager/system-connections"
      ];
    };

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;

    nsTailscale = {
      enable = true;
      # Keep LAN Blocky authoritative so Headscale Split DNS never routes cross-host server traffic onto tailscale0
      acceptDns = false;
      # Tag (tag:server) is enforced server-side in Headscale; source-IP rules provide the hard host-level boundary
      peerRules = [
        {
          # Edge proxy: allow only mTLS websecure-edge (:8443), blocking non-mTLS :443 and SSH
          sourceIP = systemsConfig.vps.tsIP;
          tcpPorts = [8443];
        }
        {
          # Admin workstation: allow SSH for nh remote deployments and HTTPS over Tailscale
          sourceIP = systemsConfig.wsl.tsIP;
          tcpPorts = [22 443 2222];
        }
      ];
    };

    # Required for Antigravity AI / VS Code server (enables nix-ld and auto-fix patching for .antigravity-ide-server)
    nsVscodeServer.enable = true;
  };

  # Move high-wear / burst writes off soldered eMMC onto NVMe (@state).
  # Declared directly via impermanence (not nsPersistence.extraDirectories) to preserve exact group/mode bits.
  environment.persistence."${systemInfo.persistStateDir}".directories = [
    {
      directory = "/var/log/journal";
      user = "root";
      group = "systemd-journal";
      mode = "2755";
    }
    {
      directory = "/tmp";
      user = "root";
      group = "root";
      mode = "1777";
    }
    {
      directory = "/var/tmp";
      user = "root";
      group = "root";
      mode = "1777";
    }
  ];

  # Permissions Fix for Podman on Btrfs
  # This ensures Btrfs can delete subvolumes without sudo
  services.btrfs.autoScrub.enable = true;

  # Fallback DNS to avoid deadlocks when blocky is down/restarting
  services.resolved = {
    enable = true;
    settings.Resolve.FallbackDNS = [
      "9.9.9.9"
      "149.112.112.112"
      "2620:fe::fe"
      "2620:fe::9"
    ];
  };

  # Isolate untrusted IoT VLAN (VLAN 30):
  # - deny-interfaces: Stops host Avahi mDNS responder from advertising m1s.local on IoT VLAN.
  # - openFirewall = false: Disables NixOS's default interface-blind global rules (-p tcp --dport 22/5353),
  #   preventing SSH and Avahi from bleeding onto the IoT VLAN. Ports are scoped strictly per-interface below.
  services.avahi.settings.server.deny-interfaces = ["iot"];
  services.avahi.openFirewall = false;
  services.openssh.openFirewall = false;

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    useNetworkd = true;
    useDHCP = false;

    nameservers = [
      systemInfo.hostIP
      systemInfo.hostIPv6
    ];

    # hosts = {
    #   "127.0.0.1" = [
    #     "auth.${systemInfo.domain}"
    #   ];
    # };

    # Resolve the Headscale control server without DNS so tailscaled can join the mesh
    # even when DNS (blocky on m1s) is unavailable.
    hosts."${systemsConfig.vps.hostIP}" = ["hs.${systemInfo.domain}"];

    resolvconf.extraOptions = ["timeout:2"];

    # CONFIG: NixOS System Firewall Configuration
    nftables.enable = true;
    firewall = {
      enable = true;
      # Default-drop forwarded IPv4+IPv6 traffic so tailscale0 cannot transit into LAN or IoT VLAN
      filterForward = true;
      interfaces."end0" = {
        allowedTCPPorts = [
          22 # Need because openFirewall = false
          53
          80
          443
          2222
          8123 # Home Assistant Web UI
        ];
        allowedUDPPorts = [
          53
          5353 # mDNS (Matter, HomeKit, Google Cast, ESPHome)
        ];
      };
      interfaces."iot" = {
        allowedTCPPorts = [
          53
          1883 # MQTT
          # 6053 # ESPHome device discovery
          8060 # Sofabaton
          8123 # Home Assistant Web UI
          8200 # Sofabaton
          8883 # MQTT over TLS
        ];
        # allowedTCPPortRanges = [
        #   # Sofabaton
        #   {
        #     from = 8000;
        #     to = 8003;
        #   }
        #   # Sofabaton
        #   {
        #     from = 8201;
        #     to = 8231;
        #   }
        # ];
        allowedUDPPorts = [
          53
          1900 # SSDP / UPnP discovery
          5353 # mDNS (Matter, HomeKit, Google Cast, ESPHome device discovery)
          5540 # Matter commissioning & discovery
          5683 # CoAP (Matter, Thread, Zigbee)
          8102 # Sofabaton
        ];
      };
    };

    networkmanager.enable = false;
  };

  systemd.network = {
    enable = true;

    netdevs."30-iot" = {
      netdevConfig = {
        Kind = "vlan";
        Name = "iot";
        MACAddress = systemInfo.iotMACAddress;
      };
      vlanConfig.Id = 30;
    };

    # Physical NIC (Rockchip end0 on ODROID-M1S)
    networks."10-lan" = {
      matchConfig.Name = "end0";
      vlan = ["iot"];
      address =
        [
          "${systemInfo.hostIP}/24"
        ]
        ++ lib.optional ((systemInfo.hostIPv6 or null) != null && systemInfo.hostIPv6 != "")
        "${systemInfo.hostIPv6}/64";
      gateway = [
        systemInfo.gateway
      ];
      networkConfig = {
        IPv6AcceptRA = true;
        IPv6PrivacyExtensions = "no";
      };
      ipv6AcceptRAConfig = {
        UseGateway = false;
        UseDNS = false;
      };
    };

    # Tagged IoT VLAN
    networks."30-iot" = {
      matchConfig.Name = "iot";
      address = [
        "${systemInfo.iotIP}/24"
      ];
      networkConfig = {
        # DHCP Settings
        # DHCP = "ipv4";
        # IPv6AcceptRA = true;
        LinkLocalAddressing = "ipv6";
      };
      # DHCP Settings
      # dhcpV4Config = {
      #   UseGateway = false; # Prevent asymmetric default routing
      #   UseRoutes = false;
      #   UseDNS = false; # Do not use IoT DNS server
      # };
      # ipv6AcceptRAConfig = {
      #   UseGateway = false; # Prevent IoT from becoming the default IPv6 gateway
      #   UseDNS = false;
      # };
      linkConfig.RequiredForOnline = "no";
    };
  };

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

  # Disable local docs/man generation to avoid mandb warnings and speed up ARM rebuilds
  documentation.enable = false;
}
