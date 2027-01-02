{
  pkgs,
  lib,
  config,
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

  # VirtioFS share for persistStorageDir
  fileSystems."${systemInfo.persistStorageDir}" = {
    device = "nixvm-persist_storage";
    fsType = "virtiofs";
    options = ["defaults" "nofail" "_netdev" "rw"];
    neededForBoot = true;
  };

  # QEMU Guest Agent enables fsfreeze snapshots from Proxmox VE
  services.qemuGuest.enable = true;

  # Intel Alder Lake-UP3 Iris Xe iGPU passthrough for hardware-accelerated ML (OpenVINO) and media
  hardware = {
    # Provides i915 Alder Lake-P/UP3 DMC/GuC/HuC firmware (linux-firmware)
    enableRedistributableFirmware = true;
    graphics = {
      enable = true;
      extraPackages = with pkgs; [
        intel-media-driver # VA-API (iHD) driver for Gen12+ Intel GPUs
        vpl-gpu-rt # oneVPL runtime for QuickSync
        intel-compute-runtime # OpenCL / Level Zero runtime for OpenVINO
      ];
    };
  };

  # Memory overcommit required for Redis/Valkey (Paperless task queue) background saving
  boot.kernel.sysctl = {
    "vm.overcommit_memory" = 1;
  };

  # CONFIG: Sops Secret Files
  modules.sops.sopsFiles = [
    "apps-vops/apps-forgejo.yaml"
    "apps-vops/apps-ingress.yaml"
    "apps-vops/apps-iot.yaml"
    "apps-vops/apps-observe.yaml"
    "apps-vops/apps-services.yaml"
    "apps-vops/apps-smtp.yaml"

    "apps-vops/oidc-observe.yaml"
    "apps-vops/oidc-services.yaml"
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsNodeExporter.enable = true;

    nsPersistence = {
      enable = true;
      media.enable = true;
    };

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;

    nsTailscale = {
      enable = true;
      # Keep LAN Blocky authoritative so Headscale Split DNS never routes cross-host server traffic onto tailscale0
      acceptDns = false;
      # Tags (tag:server, tag:backup-target) are enforced server-side in Headscale; source-IP rules provide the hard host-level boundary
      peerRules = [
        {
          # Edge proxy: allow only mTLS websecure-edge (:8443) and append-only BorgBackup SSH (:22, restricted to user borg)
          sourceIP = systemsConfig.vps.tsIP;
          tcpPorts = [22 8443];
        }
        {
          # Admin workstation: allow SSH for nh remote deployments and HTTPS over Tailscale
          sourceIP = systemsConfig.wsl.tsIP;
          tcpPorts = [22 443];
        }
      ];
    };

    # Required for Antigravity AI / VS Code server (enables nix-ld and auto-fix patching for .antigravity-ide-server)
    nsVscodeServer.enable = true;
  };

  # Scope SSH and Avahi strictly per-interface so global rules do not bleed onto tailscale0
  services.avahi.openFirewall = false;
  services.openssh = {
    openFirewall = false;
    # Restrict SSH logins originating from vps over Tailscale strictly to the append-only borg account
    extraConfig = ''
      Match Address ${systemsConfig.vps.tsIP}
        AllowUsers borg
    '';
  };

  # Fallback DNS so nixvm can resolve smtp.gmail.com to send email alerts if m1s/blocky is down
  services.resolved = {
    enable = true;
    settings.Resolve.FallbackDNS = [
      "9.9.9.9"
      "149.112.112.112"
      "2620:fe::fe"
      "2620:fe::9"
    ];
  };

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    useNetworkd = true;
    useDHCP = false;

    # gaiConfig = ''
    #   precedence ::ffff:0:0/96 100
    # '';

    nameservers = [
      systemsConfig.m1s.hostIP
      systemsConfig.m1s.hostIPv6
      # "9.9.9.9" # Fallback DNS to avoid deadlocks when m1s/blocky is down/restarting
    ];

    resolvconf.extraOptions = ["timeout:2"];

    # Resolve the Headscale control server without DNS so tailscaled can join the mesh
    # even when DNS (blocky on m1s) is unavailable.
    hosts."${systemsConfig.vps.hostIP}" = ["hs.${systemInfo.domain}"];

    # CONFIG: NixOS System Firewall Configuration
    nftables.enable = true;
    firewall = {
      enable = true;
      # Default-drop forwarded IPv4+IPv6 traffic so tailscale0 cannot transit into LAN
      filterForward = true;
      interfaces."ens18" = {
        allowedTCPPorts = [
          21 # Paperless FTP
          22 # Needed because services.openssh.openFirewall = false
          80
          443
          6055 # ESPHome Remote Build Server
        ];
        allowedTCPPortRanges = [
          # Paperless FTP passive mode
          {
            from = 40000;
            to = 40009;
          }
        ];
        allowedUDPPorts = [
          5353 # mDNS (needed because services.avahi.openFirewall = false)
        ];
      };
    };

    networkmanager.enable = false;
  };

  systemd.network = {
    enable = true;

    networks."10-lan" = {
      matchConfig.Name = "ens18";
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
  };

  # List services that you want to enable:

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    curl
    # Required by nh for remote package diffs when the old closure is absent locally
    dix
    gitMinimal
    jq
    # nodejs
    # python3 # for ansible and scripting
    wget
  ];

  # Base user attributes are generated from systems/system-users.nix via systems/users-module.nix.
  # Append GPU device groups at mkDefault priority so they merge with vops's registry extraGroups.
  users.users.vops.extraGroups = lib.mkDefault [
    "render"
    "video"
  ];
  # Allow admin to inspect remote Borg repo dirs/sizes (0750 borg:borg) without sudo; cannot decrypt without root passphrases
  users.users.admin.extraGroups = lib.mkDefault [
    "borg"
  ];

  # Sops Templates for Container Environment Files (decrypted by root at system level)
  sops.templates = {
    "alertmanager-ntfy-auth.yml" = {
      content = ''
        ntfy:
          auth:
            token: "${config.sops.placeholder."ntfy/alert_publisher_token"}"
      '';
      owner = "vops";
      group = "users";
      mode = "0440";
    };

    "syncstorage-rs-db-url" = {
      content = "postgres://syncstorage-rs_db_user:${config.sops.placeholder."syncstorage-rs/db_password"}@127.0.0.1:5432/syncstorage-rs";
      owner = "vops";
      group = "users";
      mode = "0440";
    };
  };
}
