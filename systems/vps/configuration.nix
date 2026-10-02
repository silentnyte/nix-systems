{
  lib,
  pkgs,
  systemInfo,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
  ];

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
      nsTailscale = {
        loginServer = "https://hs.${systemInfo.domain}";
        trusted = false;
        allowedTCPPorts = [];
        allowedUDPPorts = [];
      };
      nsRestic = {
        repositories.offsite = {
          repository = "s3:https://s3.wasabisys.com/my-bucket";
          # passwordFile = config.sops.secrets."restic/password".path;
          # credentialsFile = config.sops.secrets."restic/credentials".path;
        };
      };
    }
  ];

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = systemInfo.hostIP;
    nameservers = ["8.8.8.8" "8.8.4.4"];

    resolvconf.extraOptions = ["timeout:2"];

    interfaces.ens18 = {
      useDHCP = true;

      # Optional: Static IP configuration
      # ipv4.addresses = [
      #   {
      #     address = "192.0.2.10";
      #     prefixLength = 24;
      #   }
      # ];
    };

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
        iptables -I FORWARD -i ens18 -d 172.16.0.0/12 -j DROP
        iptables -I FORWARD -i ens18 -d 192.168.0.0/16 -j DROP
      '';
    };

    # useNetworkd = false;

    networkmanager.enable = false;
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

  # Route hs domain directly to local Traefik (127.0.0.1) on VPS.
  # This avoids public DNS/Cloudflare CDN proxying Headscale (which breaks Tailscale tunnels).
  networking.hosts = {
    "127.0.0.1" = [
      "hs.${systemInfo.domain}"
    ];
  };
}
