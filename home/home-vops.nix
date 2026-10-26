{
  inputs,
  lib,
  ...
}: {
  imports = [
    inputs.nix-quadlet-stacks.stackModules.default
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmTidy"
    "hmNeoVim"
    "hmShells"
    "hmQuadletNix"
    "hmPodman"
  ];
}
