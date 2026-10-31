{inputs, ...}: {
  imports = [
    inputs.nix-quadlet-stacks.stackModules.default
    ../systems/vps/edge-ingress.nix
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmTidy.enable = true;
    hmNeoVim.enable = true;
    hmShells.enable = true;
    hmQuadletNix.enable = true;
    hmPodman.enable = true;
  };
}
