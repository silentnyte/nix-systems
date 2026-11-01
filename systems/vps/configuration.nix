{
  config,
  pkgs,
  lib,
  systemInfo,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ./borgbackup.nix
  ];

  zramSwap = {
    enable = true;
    memoryPercent = 40;
    algorithm = "zstd";
  };

  # CONFIG: Sops Secret Files
  modules.sops.sopsFiles = [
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
    nsPodman = {
      enable = true;
      enableBtrfs = true;
    };

    nsTailscale = {
      enable = true;
      loginServer = "https://hs.${systemInfo.domain}";
      trusted = false;
      extraUpFlags = ["--advertise-tags=tag:edge"];
      allowedTCPPorts = [22];
      allowedUDPPorts = [];
    };
  };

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
    firewall = {
      enable = true;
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
      extraCommands = ''
        # Drop any forwarded packets coming from the public interface (ens18) destined for private networks
        iptables -I FORWARD -i ens18 -d 10.0.0.0/8 -j DROP
        iptables -I FORWARD -i ens18 -d 192.168.0.0/16 -j DROP
        iptables -I FORWARD -i ens18 -d 172.16.0.0/12 -j DROP
      '';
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

  # Sops Templates for Container Configuration Files (decrypted by root at system level)
  sops.templates = {
    "traefik-edge-proxy-auth.yml" = {
      content = ''
        http:
          middlewares:
            edge-proxy-auth:
              headers:
                customRequestHeaders:
                  X-Proxy-Signature: "${config.sops.placeholder."traefik/edge_proxy_signature"}"
      '';
      owner = "vops";
      group = "users";
      mode = "0440";
    };
  };
}
