{
  pkgs,
  lib,
  systemInfo,
  inputs,
  ...
}: {
  imports = [
    inputs.nixos-wsl.nixosModules.default
  ];

  wsl = {
    enable = true;
    defaultUser = "admin";
    startMenuLaunchers = true;
    # Support running ARM64 code on x64 WSL
    interop.register = true;
  };

  # Override WSL's default user UID (1000) to match the canonical admin UID (1001)
  # to avoid conflicting definitions and UID collision with the vops user (1000).
  users.users.admin.uid = systemInfo.adminUser.uid;

  # Mount the persistent storage VHDX for persistStorageDir
  # fileSystems."${systemInfo.persistStorageDir}" = {
  #   device = "/dev/disk/by-label/persistStorage";
  #   fsType = "ext4";
  #   options = ["noatime" "nofail"];
  # };

  # Networking
  networking = {
    inherit (systemInfo) hostName;
    resolvconf.extraOptions = ["timeout:2"];
    firewall.enable = false; # WSL handles Windows side firewall, usually bypasses guest firewall
  };

  # Enable aarch64-linux emulation
  boot.binfmt.emulatedSystems = ["aarch64-linux"];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsPersistence = {
      enable = true;
      enableImpermanence = false;
    };

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;
  };

  # Dev environment tools
  environment.systemPackages = with pkgs; [
    curl
    gitMinimal
    jq
    # nodejs
    python3 # for ansible and scripting
    sqlite
    wget
  ];

  # Change default SSH port for WSL
  services.openssh.ports = [2222];

  # Disable sops secrets decryption on WSL system for initial setup
  # modules.sops.enable = false;
}
