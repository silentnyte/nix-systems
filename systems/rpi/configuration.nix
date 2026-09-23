{
  pkgs,
  lib,
  systemInfo,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = lib.mkMerge [
    (lib.myLib.enableModules [
      "nsDockerRootless"
    ])
  ];

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = "192.0.2.10";
    # nameservers = [ defaultGateway ];

    resolvconf.extraOptions = ["timeout:2"];

    interfaces.eth0 = {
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
        53
        80
        443
      ];
      allowedUDPPorts = [53];
    };

    # useNetworkd = true;
    networkmanager.enable = false;
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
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
}
