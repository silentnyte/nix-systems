{
  config,
  lib,
  pkgs,
  systemInfo,
  systemsConfig,
  inputs,
  ...
}: {
  imports = [
    inputs.nixos-wsl.nixosModules.default
  ];

  wsl = {
    enable = true;
    defaultUser = "admin";
    startMenuLaunchers = true;
    # Support running ARM64 code on x64 WSL
    interop.register = true;
    # Use Windows host GPU drivers (/usr/lib/wsl/lib) instead of building Linux NVIDIA kernel modules
    useWindowsDriver = true;
    # Expose standard tools in /bin so non-login `wsl.exe --exec` calls (e.g., Zed remote
    # extension uploads via `cp`) find them without `/run/current-system/sw/bin` on PATH
    extraBin = with pkgs; [
      {src = "${coreutils}/bin/cp";}
      {src = "${coreutils}/bin/mkdir";}
      {src = "${coreutils}/bin/rm";}
      {src = "${coreutils}/bin/mv";}
      {src = "${coreutils}/bin/cat";}
      {src = "${coreutils}/bin/uname";}
      {src = "${coreutils}/bin/dirname";}
      {src = "${coreutils}/bin/readlink";}
      {src = "${coreutils}/bin/ls";}
      {src = "${coreutils}/bin/chmod";}
      {src = "${gnutar}/bin/tar";}
      {src = "${gzip}/bin/gzip";}
    ];
  };

  # Override WSL's default user UID (1000) to match the canonical admin UID (1001)
  # to avoid conflicting definitions and UID collision with the vops user (1000).
  users.users.admin.uid = systemInfo.adminUser.uid;

  # Mount the persistent storage VHDX for persistStorageDir
  # fileSystems."${systemInfo.persistStorageDir}" = {
  #   device = "/dev/disk/by-label/persistStorage";
  #   fsType = "ext4";
  #   options = ["noatime" "nofail"];
  # };

  # Networking
  networking = {
    inherit (systemInfo) hostName;
    resolvconf.extraOptions = ["timeout:2"];
    firewall.enable = false; # WSL handles Windows side firewall, usually bypasses guest firewall

    # Resolve the Headscale control server without DNS so tailscaled can join the mesh
    # even when DNS is unavailable.
    hosts."${systemsConfig.vps.hostIP}" = ["hs.${systemInfo.domain}"];
  };

  # Enable aarch64-linux emulation
  boot.binfmt.emulatedSystems = ["aarch64-linux"];

  # CONFIG: Sops Secret Files (apps-wsl.yaml is auto-loaded by modules.sops)
  modules.sops.sopsFiles = [
    "apps-vops/apps-renovate.yaml"
  ];
  # Allow admin (primary group users) to read selected tokens alongside vops
  sops.secrets."llama-cpp/hf_token".mode = lib.mkForce "0440";
  sops.secrets."forgejo/dep_updater_token".mode = lib.mkForce "0440";
  sops.secrets."renovate/github_token".mode = lib.mkForce "0440";

  # Auto-sign locally built store paths so vps can accept closures without @wheel in trusted-users
  nix.settings.secret-key-files = [
    config.sops.secrets."nix/signing-key".path
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsPersistence = {
      enable = true;
      enableImpermanence = false;
    };

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;

    nsTailscale = {
      enable = true;
      # Keep LAN Blocky authoritative so Headscale Split DNS never routes cross-host server traffic onto tailscale0
      acceptDns = false;
    };

    # Required for Antigravity AI / VS Code server (enables nix-ld and auto-fix patching for .antigravity-ide-server)
    nsVscodeServer.enable = true;
  };

  # Dev environment tools
  environment.systemPackages = with pkgs; [
    curl
    gitMinimal
    jq
    nodejs
    python3 # for ansible and scripting
    sqlite
    wget
  ];

  # NVIDIA Container Toolkit CDI generation for GPU passthrough in Podman (e.g., Ollama)
  # Stub hardware.nvidia.package so nixpkgs does not pull unfree Linux nvidia-x11 on WSL
  hardware.nvidia.package = pkgs.runCommand "nvidia-wsl-stub" {} "mkdir -p $out/lib";
  hardware.nvidia-container-toolkit = {
    enable = true;
    discovery-mode = "wsl";
    suppressNvidiaDriverAssertion = true;
    mount-nvidia-executables = false;
    mount-nvidia-docker-1-directories = false;
  };

  # Change default SSH port for WSL
  services.openssh.ports = [2222];

  # Disable sops secrets decryption on WSL system for initial setup
  # modules.sops.enable = false;
}
