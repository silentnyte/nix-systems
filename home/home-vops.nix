{inputs, ...}: {
  imports = [
    inputs.nix-quadlet-stacks.stackModules.default
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmTidy.enable = true;
    hmNeoVim.enable = true;
    hmShells.enable = true;
    hmPodman = {
      enable = true;
      enableQuadlet = true;
    };
  };
}
