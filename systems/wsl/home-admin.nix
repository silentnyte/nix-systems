{
  config,
  pkgs,
  lib,
  inputs,
  systemInfo,
  systemsConfig,
  unstable,
  ...
}: let
  hfTokenPath = config.sops.secrets."llama-cpp/hf_token".path;
  renovateTokenPath = config.sops.secrets."renovate/forgejo_token".path;
  renovateGithubTokenPath = config.sops.secrets."renovate/github_token".path;
in {
  imports = [
    ../../home/home-admin.nix # Import base admin config
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmGit.enable = true; # defaults to hmUser
    hmVscodeServer.enable = true;
  };

  home.sessionPath = [
    "${systemInfo.persistStorageDir}/nix-platform/nix-systems/scripts"
  ];

  home.sessionVariables = {
    # CONFIG: Set local nix directories
    NH_FLAKE = "${systemInfo.persistStorageDir}/nix-platform/nix-systems";
    NH_PRIVATE = "${systemInfo.persistStorageDir}/nix-platform/nix-private";
    PLATFORM_DIR = "${systemInfo.persistStorageDir}/nix-platform";
    SOPS_CONFIG = "${systemInfo.persistStorageDir}/nix-platform/nix-private/secrets/.sops.yaml";
    SOPS_AGE_KEY_FILE = "${systemInfo.persistStorageDir}/nix-platform/nix-private/secrets/keys.txt";
  };

  # Load tokens from sops-nix at shell init so secrets never enter /nix/store
  programs.fish.shellInit = ''
    if test -r ${hfTokenPath}
      set -gx HF_TOKEN (string trim < ${hfTokenPath})
    end
    if test -r ${renovateTokenPath}
      set -gx RENOVATE_TOKEN (string trim < ${renovateTokenPath})
    end
    if test -r ${renovateGithubTokenPath}
      set -gx RENOVATE_GITHUB_COM_TOKEN (string trim < ${renovateGithubTokenPath})
    end
  '';

  programs.bash.initExtra = ''
    if [ -r "${hfTokenPath}" ]; then
      export HF_TOKEN="$(tr -d '\r\n' < "${hfTokenPath}")"
    fi
    if [ -r "${renovateTokenPath}" ]; then
      export RENOVATE_TOKEN="$(tr -d '\r\n' < "${renovateTokenPath}")"
    fi
    if [ -r "${renovateGithubTokenPath}" ]; then
      export RENOVATE_GITHUB_COM_TOKEN="$(tr -d '\r\n' < "${renovateGithubTokenPath}")"
    fi
  '';

  # Automatically ensure git hooks and central configurations are installed
  home.activation.installGitHooks = lib.hm.dag.entryAfter ["writeBoundary"] ''
    $DRY_RUN_CMD ${systemInfo.persistStorageDir}/nix-platform/nix-systems/scripts/install-git-hooks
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
      nixvm = {
        host = "nixvm";
        hostname = systemsConfig.nixvm.tsIP;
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
      nixvm-vops = {
        host = "nixvm-vops";
        hostname = systemsConfig.nixvm.tsIP;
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

    # Remote deployments (tsIP -> .local -> hostIP via nh-remote)
    nh-m1s = "nh-remote m1s";
    nh-nixvm = "nh-remote nixvm";
    # Run `nh-vps test` before `nh-vps` for network/firewall/Tailscale changes (single-path Tailscale SSH)
    nh-vps = "nh-remote vps";

    # System maintenance (clean journal & reboot via SSH config tsIP aliases)
    flush-m1s = "ssh -t m1s \"sudo sh -c 'journalctl --flush --rotate && journalctl --vacuum-time=1s && reboot'\"";
    flush-nixvm = "ssh -t nixvm \"sudo sh -c 'journalctl --flush --rotate && journalctl --vacuum-time=1s && reboot'\"";
    flush-vps = "ssh -t vps \"sudo sh -c 'journalctl --flush --rotate && journalctl --vacuum-time=1s && reboot'\"";

    # User systemd service units (vops via SSH config tsIP aliases)
    svc-m1s = "ssh m1s \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";
    svc-nixvm = "ssh nixvm \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";
    svc-vps = "ssh -t vps \"sudo SYSTEMD_COLORS=1 systemctl --user -M vops@ list-units --no-pager --type=service --all | grep -v healthcheck\"";

    # Podman container status via SSH
    pods-m1s = "pod-ps m1s";
    pods-nixvm = "pod-ps nixvm";
    pods-vps = "pod-ps vps";

    # Flake update & check
    nfu = "nix flake update --flake path:$NH_FLAKE nix-modules hm-modules nix-quadlet-stacks nix-private";
    nsf = "sync-flakes";
    nfc = "nix flake check --all-systems --keep-going --override-input nix-private git+file://$NH_PRIVATE";

    # Code quality and documentation
    nca = "nix-check-all";
    gd = "gen-docs";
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
    basedpyright
    deadnix
    gitleaks
    ruff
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
