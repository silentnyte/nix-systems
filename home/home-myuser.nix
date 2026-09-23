{lib, ...}: {
  # CONFIG: Enable Home-Manager Modules
  hmModules = lib.myLib.enableModules [
    "hmGit" # defaults to hmUser
    "hmNeoVim"
    "hmShells"
  ];
}
