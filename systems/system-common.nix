# ./systems/system-common.nix
{
  config,
  inputs,
  lib,
  options,
  systemInfo,
  ...
}:
with lib; let
  hmUsers =
    if options ? home-manager
    then config.home-manager.users
    else {};

  wslSocketPorts = map (u: u.hmModules.hmPodman.wslSocketPort) (
    filter (
      u:
        (u.hmModules.hmPodman.enable or false)
        && (u.hmModules.hmPodman.enableWslSocket or false)
    ) (attrValues hmUsers)
  );
in {
  assertions = [
    {
      assertion = length wslSocketPorts == length (unique wslSocketPorts);
      message = "Multiple Home Manager users have hmModules.hmPodman.enableWslSocket enabled on the same wslSocketPort (${concatMapStringsSep ", " toString wslSocketPorts}). Disable enableWslSocket or assign distinct ports.";
    }
  ];

  # Common system configuration
  system.stateVersion = mkDefault "26.11";

  # <https://en.wikipedia.org/wiki/List_of_tz_database_time_zones>
  time.timeZone = mkDefault "America/New_York";
  time.hardwareClockInLocalTime = mkDefault false;

  # Select internationalisation properties.
  i18n.defaultLocale = mkDefault "en_US.UTF-8";

  i18n.extraLocaleSettings = mkDefault {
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
      enable = mkDefault true;
      nssmdns4 = mkDefault true;
      openFirewall = mkDefault true;
      settings.publish = {
        disable-publishing = mkDefault false;
        publish-addresses = mkDefault true;
        # publish-workstation = true;  # Allows device discovery
        # disable-user-service-publishing = false; # Allows daemons (Samba, CUPS, etc.) to advertise over mDNS
      };
    };

    resolved.settings.Resolve = {
      MulticastDNS = mkDefault "no";
      # Disable LLMNR to remove unnecessary 0.0.0.0:5355 / [::]:5355 TCP+UDP listeners
      LLMNR = mkDefault "no";
    };

    openssh = {
      enable = mkDefault true;
      # Declarative keys only — disallow user-writable ~/.ssh/authorized_keys*
      authorizedKeysInHomedir = mkDefault false;
      settings = {
        PermitRootLogin = mkDefault "no";
        PasswordAuthentication = mkDefault false;
        AuthorizedKeysFile = mkDefault "/etc/ssh/authorized_keys.d/%u";
      };
    };

    # Configure keymap in X11
    xserver.xkb = {
      layout = mkDefault "us";
      variant = mkDefault "";
    };
  };

  nixpkgs = {
    # Restrict unfree software to explicitly audited packages
    config = {
      allowUnfree = mkDefault false;
      allowUnfreePredicate = mkDefault (
        pkg:
          builtins.elem (getName pkg) [
            "vscode-server"
          ]
      );
    };

    # overlays = [
    #   inputs.nix-vscode-extensions.overlays.default
    #   outputs.overlays.modifications
    #   outputs.overlays.unstable-packages
    # ];
  };

  # sudo don't ask for passwords
  security.sudo.wheelNeedsPassword = mkDefault false;

  # Nix settings
  nix = {
    settings = {
      # nixpkgs sets trusted-users = ["root"] at default priority, so mkDefault would drop @wheel
      trusted-users = [
        "@wheel"
      ];
      experimental-features = [
        "nix-command"
        "flakes"
        "pipe-operators"
      ];
      warn-dirty = mkDefault false;
    };

    # Pin nixpkgs and unstable references to the ones used by the flake.
    # This results in tools like "nix search" and "nix run" to use the same nixpkgs instance as the system flake.
    # Also see option `nixpkgs.flake.setFlakeRegistry`
    registry = {
      unstable.flake = inputs.nixpkgs-unstable;
      nixpkgs.flake = inputs.nixpkgs;
    };

    gc = {
      automatic = mkDefault true;
      dates = mkDefault "weekly";
      options = mkDefault "--delete-older-than 30d";
    };
    channel.enable = false;
  };

  # systemd-oomd tuning and memory pressure configuration
  systemd = {
    oomd = {
      enableRootSlice = mkDefault true;
      enableUserSlices = mkDefault true;
      enableSystemSlice = mkDefault true;
      settings.OOM.DefaultMemoryPressureDurationSec = mkDefault "20s";
    };

    services.nix-daemon.serviceConfig.OOMScoreAdjust = mkDefault 350;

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
    fish.enable = mkDefault true;
    zsh.enable = mkDefault true;
  };

  # Hub defaults for standalone nix-modules options
  nsModules = {
    nsPersistence = {
      state.dir = mkDefault systemInfo.persistStateDir;
      storage.dir = mkDefault systemInfo.persistStorageDir;
      media.dir = mkDefault systemInfo.persistMediaDir;
      users = mkDefault systemInfo.users;
      stacks.users = mkDefault ["vops"];
    };
    nsTailscale.loginServer = mkIf ((systemInfo.domain or null) != null) (
      mkDefault "https://hs.${systemInfo.domain}"
    );
    # Normal priority so containerSubnet merges with nsNodeExporter's base loopback/bridge CIDRs (mkForce replaces all)
    nsNodeExporter.internalAllowedRanges =
      optional ((systemInfo.containerSubnet or null) != null)
      "${systemInfo.containerSubnet}.0/24";
    nsWireguardHost.ips = mkIf ((systemInfo.wgIP or null) != null) (
      mkDefault ["${systemInfo.wgIP}/24"]
    );
  };
}
