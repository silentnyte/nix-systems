{
  pkgs,
  inputs,
  ...
}: {
  imports = [
    ../../home/home-vops.nix # Import base vops config
    ./stacks-vops.nix
  ];
  home.packages = [
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.google-antigravity-cli
  ];
}
