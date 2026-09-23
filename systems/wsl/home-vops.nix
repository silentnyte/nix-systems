{...}: {
  imports = [
    ../../home/home-vops.nix # Import base vops config
  ];

  # Disable sops secrets decryption on WSL for initial setup
  # modules.sops.enable = false;
}
