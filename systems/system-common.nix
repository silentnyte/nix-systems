# ./systems/system-common.nix
{
  inputs,
  lib,
  ...
}: {
  # Common system configuration
  system.stateVersion = "25.11";

  # <https://en.wikipedia.org/wiki/List_of_tz_database_time_zones>
  time.timeZone = "America/New_York";
  time.hardwareClockInLocalTime = false;

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Common Services
  services = {
    # Enable mDNS for `hostname.local` addresses
    avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
      publish = {
        enable = true;
        addresses = true;
        # workstation = true;  # Allows device discovery
        # userServices = true; # Allows daemons (Samba, CUPS, etc.) to advertise over mDNS
      };
    };

    openssh = {
      enable = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        AuthorizedKeysFile = ".ssh/authorized_keys .ssh/authorized_keys2 /etc/ssh/authorized_keys.d/%u";
      };
    };

    # Configure keymap in X11
    xserver.xkb = {
      layout = "us";
      variant = "";
    };
  };

  nixpkgs = {
    # Restrict unfree software to explicitly audited packages
    config = {
      allowUnfree = false;
      allowUnfreePredicate = pkg:
        builtins.elem (lib.getName pkg) [
          "vscode-server"
        ];
    };

    # overlays = [
    #   inputs.nix-vscode-extensions.overlays.default
    #   outputs.overlays.modifications
    #   outputs.overlays.unstable-packages
    # ];
  };

  # sudo don't ask for passwords
  security.sudo.wheelNeedsPassword = false;

  # Nix settings
  nix = {
    settings = {
      trusted-users = [
        "root"
        "@wheel"
      ];
      experimental-features = [
        "nix-command"
        "flakes"
        "pipe-operators"
      ];
      warn-dirty = false;
    };

    # Pin nixpkgs and unstable references to the ones used by the flake.
    # This results in tools like "nix search" and "nix run" to use the same nixpkgs instance as the system flake.
    # Also see option `nixpkgs.flake.setFlakeRegistry`
    registry = {
      unstable.flake = inputs.nixpkgs-unstable;
      nixpkgs.flake = inputs.nixpkgs;
    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
    channel.enable = false;
  };

  # systemd-oomd tuning and memory pressure configuration
  systemd = {
    oomd = {
      enable = true;
      enableRootSlice = true;
      enableUserSlices = true;
      enableSystemSlice = true;
      settings.OOM.DefaultMemoryPressureDurationSec = "20s";
    };

    services.nix-daemon.serviceConfig.OOMScoreAdjust = 350;

    tmpfiles.settings."10-oomd-root".w = {
      # Enables storing of the kernel log (including stack trace) into pstore upon a panic or crash.
      "/sys/module/kernel/parameters/crash_kexec_post_notifiers" = {
        age = "-";
        argument = "Y";
      };
    };
  };

  programs = {
    # TODO(cleanup): Cleanup shell support
    # Enable shell support, bash is always enabled
    fish.enable = true;
    zsh.enable = true;

    # nix-ld = {
    #   enable = true;
    #   package = pkgs.nix-ld-rs;
    # };
  };
}
