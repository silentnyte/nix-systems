{
  lib,
  pkgs,
  systemInfo,
  unstable,
  ...
}: {
  imports = [
    ../../home/home-admin.nix # Import base admin config
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmGit" # defaults to hmUser
  ];

  home.sessionPath = [
    "${systemInfo.persistStorageDir}/nix-platform/nix-system-config/scripts"
  ];

  home.sessionVariables = {
    # CONFIG: Set local nix directories
    NH_FLAKE = "${systemInfo.persistStorageDir}/nix-platform/nix-system-config";
    NH_PRIVATE = "${systemInfo.persistStorageDir}/nix-platform/nix-private";
    PLATFORM_DIR = "${systemInfo.persistStorageDir}/nix-platform";
  };

  home.shellAliases = {
    nixos-rebuild-host = "sudo -E nixos-rebuild switch --flake path:\$NH_FLAKE#\$(hostname)";
    nixos-rebuild-private = "sudo -E nixos-rebuild switch --flake path:\$NH_FLAKE#\$(hostname) --override-input nix-private path:\$NH_PRIVATE";
    nhp = "nh os switch -- --override-input nix-private path:\$NH_PRIVATE";
    nhr = "nh-remote";
  };

  # Development packages for the admin user
  home.packages = with pkgs; [
    # Core tools
    nix
    home-manager
    git
    nixos-anywhere

    # Troubleshooting
    dnsutils

    # Secrets management
    sops
    ssh-to-age
    age

    # Formatting and linting
    alejandra
    deadnix
    unstable.statix

    # Build and debugging
    nix-output-monitor
    nvd
    nix-tree

    # System rebuilds
    nh
  ];

  # Disable sops secrets decryption on WSL for initial setup
  # modules.sops.enable = false;
}
