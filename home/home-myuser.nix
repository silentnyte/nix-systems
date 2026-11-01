{...}: {
  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmGit.enable = true; # defaults to hmUser
    hmNeoVim.enable = true;
    hmShells.enable = true;
  };
}
