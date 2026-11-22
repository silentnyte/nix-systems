{
  config,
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
    ./edge-headscale.nix
  ];

  zramSwap = {
    enable = true;
    memoryPercent = 40;
    algorithm = "zstd";
  };

  # CONFIG: Sops Secret Files
  modules.sops.sopsFiles = [
    "apps-vops/apps-internal.yaml"
    "apps-vops/apps-edge.yaml"
    "apps-vops/oidc-edge.yaml"
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsCrowdsecFirewallBouncer = {
      enable = true;
      apiKey = config.sops.secrets."crowdsec/bouncer_key_firewall".path;
    };

    nsNodeExporter.enable = true;

    nsPersistence.enable = true;

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;

    nsTailscale = {
      enable = true;
      # Tag (tag:edge) is enforced server-side in Headscale; restrict SSH on tailscale0 strictly to wsl
      peerRules = [
        {
          sourceIP = systemsConfig.wsl.tsIP;
          tcpPorts = [22];
        }
      ];
    };
  };

  # Disable mDNS daemon (UDP 5353) and global WAN SSH exposure on public edge VPS
  services.avahi.enable = false;
  services.openssh.openFirewall = false;

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    useNetworkd = true;
    useDHCP = false;

    nameservers = [
      "9.9.9.9"
      "149.112.112.112"
      "2620:fe::fe"
      "2620:fe::9"
    ];

    resolvconf.extraOptions = ["timeout:2"];

    # CONFIG: NixOS System Firewall Configuration
    nftables.enable = true;
    firewall = {
      enable = true;
      filterForward = true; # Default-drop forwarded IPv4+IPv6 traffic (S-21)
      allowedTCPPorts = [
        80
        443
        # 7000 # FRPS
      ];
      allowedUDPPorts = [
        # 21820 # Pangolin
        # 51820 # Pangolin
        3478 # Headscale STUN
        # 51842 # Wireguard
      ];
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

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    btrfs-progs
    curl
    gitMinimal
    jq
    # nodejs
    # python3 # for ansible and scripting
    wget
  ];

  # Base user attributes are generated from systems/system-users.nix via systems/users-module.nix.
  # Only host-specific overrides are set here.
  sops.secrets."users/admin/sudo-password-vps".neededForUsers = true;
  # Required so hashedPasswordFile updates existing /etc/shadow entries on switch
  users.mutableUsers = false;
  users.users.admin.hashedPasswordFile = config.sops.secrets."users/admin/sudo-password-vps".path;
  security.sudo = {
    wheelNeedsPassword = true;
    # Allow passwordless nh remote activation (--elevation-strategy passwordless) and flush-vps
    # maintenance while requiring a password for all other sudo commands.
    extraRules = [
      {
        users = ["admin"];
        commands = [
          {
            command = "/run/current-system/sw/bin/nix build --no-link --profile /nix/var/nix/profiles/system *";
            options = ["NOPASSWD"];
          }
          {
            command = "/run/current-system/sw/bin/nix-env -p /nix/var/nix/profiles/system *";
            options = ["NOPASSWD"];
          }
          {
            command = "/nix/store/*/bin/switch-to-configuration *";
            options = ["NOPASSWD" "SETENV"];
          }
          {
            command = "/run/current-system/sw/bin/journalctl --flush --rotate";
            options = ["NOPASSWD"];
          }
          {
            command = "/run/current-system/sw/bin/journalctl --vacuum-time=1s";
            options = ["NOPASSWD"];
          }
          {
            command = "/run/current-system/sw/bin/reboot \"\"";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];
  };

  # Force Podman's rootless networking (pasta) to use the physical interface (ens18)
  # instead of host-level WireGuard (wg0), which lacks a default internet gateway.
  # Also explicitly add --map-host-loopback to work around podman/podman#28718:
  virtualisation.containers.containersConf.settings = {
    network = {
      pasta_options = [
        "-i"
        "ens18"
        "--map-host-loopback=169.254.1.2"
      ];
    };
  };

  # Route hs and auth domains directly to local Traefik (127.0.0.1) on VPS.
  # This avoids public DNS/Cloudflare CDN proxying Headscale/Authelia.
  networking.hosts = {
    "127.0.0.1" = [
      "hs.${systemInfo.domain}"
      "auth.${systemInfo.domain}"
    ];
  };
}
