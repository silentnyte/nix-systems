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
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsBtrbkSnapshots.enable = true;
    nsNodeExporter.enable = true;
    nsPersistence.enable = true;
    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;
    nsVscodeServer.enable = true;
  };

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    useNetworkd = true;
    useDHCP = false;

    nameservers = [
      systemsConfig.m1s.hostIP
      # "9.9.9.9" # Fallback DNS to avoid deadlocks when m1s/blocky is down/restarting
    ];

    resolvconf.extraOptions = ["timeout:2"];

    # CONFIG: NixOS System Firewall Configuration
    firewall = {
      enable = true;
      allowedTCPPorts = [
        53
        80
        443
      ];
      allowedUDPPorts = [53];
    };

    networkmanager.enable = false;
  };

  systemd.network = {
    enable = true;

    networks."10-lan" = {
      matchConfig.Name = "eno1";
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
  # No host-specific overrides needed for this host.
  # users.users

  # FIXME(garbage-collection): Enable automatic garbage collection
  # nix.gc = {
  #   automatic = true;
  #   dates = "weekly";
  #   options = "--delete-older-than 30d";
  # };

  # nix.settings.auto-optimise-store = true;

  # FIXME(auto-upgrade): Enable automatic system upgrades
  # system.autoUpgrade = {
  #   enable = true;
  #   allowReboot = false;
  # };
}
