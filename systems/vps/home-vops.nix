{...}: {
  imports = [
    ../../home/home-vops.nix # Import base vops config
    ./stacks-vops.nix
  ];

  hmModules.hmPodman.storageDriver = "btrfs";
}
