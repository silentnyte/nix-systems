{lib, ...}: {
  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmTidy"
    "hmNeoVim"
    "hmShells"
    "hmVscodeServer"
  ];
}
