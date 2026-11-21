{
  pkgs,
  lib,
  inputs,
  systemInfo,
  systemsConfig,
  unstable,
  ...
}: {
  imports = [
    ../../home/home-admin.nix # Import base admin config
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmGit.enable = true; # defaults to hmUser
    hmVscodeServer.enable = true;
  };

  home.sessionPath = [
    "${systemInfo.persistStorageDir}/nix-platform/nix-system-config/scripts"
  ];

  home.sessionVariables = {
    # CONFIG: Set local nix directories
    NH_FLAKE = "${systemInfo.persistStorageDir}/nix-platform/nix-system-config";
    NH_PRIVATE = "${systemInfo.persistStorageDir}/nix-platform/nix-private";
    PLATFORM_DIR = "${systemInfo.persistStorageDir}/nix-platform";
    SOPS_CONFIG = "${systemInfo.persistStorageDir}/nix-platform/nix-private/secrets/.sops.yaml";
    SOPS_AGE_KEY_FILE = "${systemInfo.persistStorageDir}/nix-platform/nix-private/secrets/keys.txt";
  };

  # Automatically ensure git hooks and central configurations are installed
  home.activation.installGitHooks = lib.hm.dag.entryAfter ["writeBoundary"] ''
    $DRY_RUN_CMD ${systemInfo.persistStorageDir}/nix-platform/nix-system-config/scripts/install-git-hooks
  '';

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings = {
      # Admin access (for sudo, system maintenance)
      m1s = {
        host = "m1s";
        hostname = systemsConfig.m1s.tsIP;
        user = "admin";
      };
      nixos-pveVM = {
        host = "nixos-pveVM";
        hostname = systemsConfig.nixos-pveVM.tsIP;
        user = "admin";
      };
      pve = {
        host = "pve";
        hostname = systemsConfig.nixos-pveVM.tsIP;
        user = "admin";
      };
      vps = {
        host = "vps";
        hostname = systemsConfig.vps.tsIP;
        user = "admin";
      };

      # Vops access (for rootless podman and user services)
      m1s-vops = {
        host = "m1s-vops";
        hostname = systemsConfig.m1s.tsIP;
        user = "vops";
      };
      nixos-pveVM-vops = {
        host = "nixos-pveVM-vops";
        hostname = systemsConfig.nixos-pveVM.tsIP;
        user = "vops";
      };
      pve-vops = {
        host = "pve-vops";
        hostname = systemsConfig.nixos-pveVM.tsIP;
        user = "vops";
      };
      vps-vops = {
        host = "vps-vops";
        hostname = systemsConfig.vps.tsIP;
        user = "vops";
      };
    };
  };

  home.shellAliases = {
    nixos-rebuild-host = "sudo -E nixos-rebuild switch --flake path:$NH_FLAKE#$(hostname)";
    nixos-rebuild-private = "sudo -E nixos-rebuild switch --flake path:$NH_FLAKE#$(hostname) --override-input nix-private git+file://$NH_PRIVATE";
    nhp = "nh os switch -- --override-input nix-private git+file://$NH_PRIVATE";
    nhr = "nh-remote";

    # Remote deployments over Tailscale
    nh-m1s = "nh os switch -H m1s --target-host admin@${systemsConfig.m1s.tsIP} --elevation-strategy passwordless -- --override-input nix-private git+file://$NH_PRIVATE";
    nh-pve = "nh os switch -H nixos-pveVM --target-host admin@${systemsConfig.nixos-pveVM.tsIP} --elevation-strategy passwordless -- --override-input nix-private git+file://$NH_PRIVATE";
    nh-vps = "nh os switch -H vps --target-host admin@${systemsConfig.vps.tsIP} --elevation-strategy passwordless -- --override-input nix-private git+file://$NH_PRIVATE";

    # System maintenance (clean journal & reboot)
    flush-m1s = "ssh admin@${systemsConfig.m1s.tsIP} \"sudo journalctl --flush --rotate && sudo journalctl --vacuum-time=1s && sudo reboot\"";
    flush-pve = "ssh admin@${systemsConfig.nixos-pveVM.tsIP} \"sudo journalctl --flush --rotate && sudo journalctl --vacuum-time=1s && sudo reboot\"";
    flush-vps = "ssh admin@${systemsConfig.vps.tsIP} \"sudo journalctl --flush --rotate && sudo journalctl --vacuum-time=1s && sudo reboot\"";

    # User systemd service units (vops)
    svc-m1s = "ssh admin@${systemsConfig.m1s.tsIP} \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";
    svc-pve = "ssh admin@${systemsConfig.nixos-pveVM.tsIP} \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";
    svc-vps = "ssh -t admin@${systemsConfig.vps.tsIP} \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";

    # Podman container status via SSH
    pods-m1s = "pod-ps m1s";
    pods-pve = "pod-ps pve";
    pods-vps = "pod-ps vps";

    # Flake update & check
    nfu = "nix flake update --flake path:$NH_FLAKE nix-system-modules hm-modules nix-quadlet-stacks nix-private";
    nsf = "sync-flakes";
    nfc = "nix flake check --all-systems --keep-going --override-input nix-private git+file://$NH_PRIVATE";

    # Code quality and documentation
    nca = "nix-check-all";
    gd = "gen-docs";

    # Podman diagnostics (wrappers support optional [host], e.g. pod-ps pve)
    pod-ps = "pod-ps";
    pod-ips = "pod-ips";
    pod-traefik = "pod-traefik";
  };

  # Development packages for the admin user
  home.packages = with pkgs; [
    # Core tools
    nix
    nixos-anywhere

    # Troubleshooting
    dnsutils

    # Secrets management
    sops
    ssh-to-age
    age
    openssl

    # Formatting and linting
    alejandra
    deadnix
    gitleaks
    unstable.statix

    # Build and debugging
    nix-output-monitor
    nvd
    nix-tree

    # System rebuilds
    nh

    # Antigravity
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.google-antigravity-ide
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.google-antigravity-cli
  ];
}
