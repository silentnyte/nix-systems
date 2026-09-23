{...}: {
  imports = [
    ../../home/home-myuser.nix # Import base myuser config
  ];

  hmModules.hmJava.enable = true;
  hmModules.hmPodman.enable = true;
}
