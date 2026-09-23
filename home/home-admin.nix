{lib, ...}: {
  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmNeoVim"
    "hmShells"
    "hmVscodeServer"
  ];
}
