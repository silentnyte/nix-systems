{lib, ...}: {
  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmHousekeeping"
    "hmNeoVim"
    "hmShells"
    "hmVscodeServer"
  ];
}
