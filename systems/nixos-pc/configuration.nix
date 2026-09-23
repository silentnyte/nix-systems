{
  pkgs,
  lib,
  systemInfo,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = lib.myLib.enableModules [
    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    "nsBtrbkSnapshots"
    "nsNodeExporter"
    "nsPersistence"
    "nsPodman"
    # "nsRestic"
    "nsVscodeServer"
  ];

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = "192.0.2.10";
    # nameservers = [ defaultGateway ];

    resolvconf.extraOptions = ["timeout:2"];

    interfaces.eno1 = {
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
      ];
      allowedUDPPorts = [53];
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
