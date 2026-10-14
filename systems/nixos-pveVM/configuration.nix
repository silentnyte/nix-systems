{
  config,
  pkgs,
  lib,
  systemInfo,
  systemsConfig,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
  ];

  # VirtioFS share for persistStorageDir
  fileSystems."${systemInfo.persistStorageDir}" = {
    device = "nixos-pveVM-persist_storage";
    fsType = "virtiofs";
    options = ["defaults" "nofail" "_netdev" "rw"];
    neededForBoot = true;
  };

  # QEMU Guest Agent enables fsfreeze snapshots from Proxmox VE
  services.qemuGuest.enable = true;

  # Enable unprivileged ports for use with containers
  boot.kernel.sysctl = {
    "net.ipv4.ip_unprivileged_port_start" = 0;
    "net.ipv4.ip_forward" = 1;
    "vm.overcommit_memory" = 1;
  };

  # CONFIG: Enable NixOS System Modules
  nsModules = lib.mkMerge [
    (lib.myLib.enableModules [
      # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
      # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
      # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
      # "nsBtrbkSnapshots"
      "nsNodeExporter"
      "nsOomd"
      "nsPersistence"
      "nsPodman"
      "nsTailscale"
      "nsVscodeServer"
    ])
    {
      nsTailscale = {
        loginServer = "https://hs.${systemInfo.domain}";
        trusted = false;
        allowedTCPPorts = [
          80
          443
        ];
        allowedUDPPorts = [];
      };
    }
  ];

  # BorgBackup Configuration
  services.borgbackup.jobs = let
    dbHooks = lib.myLib.mkDatabaseDumpHooks {
      inherit pkgs;
      dumpDir = "${systemInfo.persistBackupDir}/dumps";
      localHMConfig = config.home-manager.users.vops;
    };
    notify = pkgs.writeShellScript "borg-notify" ''
      JOB="''${1:-backup}"; STATUS="''${2:-0}"; DUR="$(( $(date +%s) - START_TIME ))s"
      TOKEN=$(cat "${config.sops.secrets."ntfy/ntfy_admin_token".path}" 2>/dev/null || true)
      AUTH_HEADER=()
      if [ -n "$TOKEN" ]; then
        AUTH_HEADER=(-H "Authorization: Bearer $TOKEN")
      fi

      if [ "$STATUS" -eq 0 ]; then
        ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
          "''${AUTH_HEADER[@]}" \
          -H "Title: BorgBackup Success: $JOB on ${config.networking.hostName}" \
          -H "Tags: white_check_mark,backup" -H "Priority: default" \
          -d "Backup job '$JOB' on ${config.networking.hostName} completed successfully in $DUR." \
          "https://ntfy.${systemInfo.domain}/alerts" || true
      else
        ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
          "''${AUTH_HEADER[@]}" \
          -H "Title: BorgBackup Failure: $JOB on ${config.networking.hostName}" \
          -H "Tags: warning,backup" -H "Priority: high" \
          -d "Backup job '$JOB' on ${config.networking.hostName} failed with exit code $STATUS after $DUR." \
          "https://ntfy.${systemInfo.domain}/alerts" || true
      fi
    '';
    base = {
      paths = [
        "${systemInfo.persistStorageDir}/home/vops/stacks/config"
        "${systemInfo.persistStateDir}/home/vops/stacks/data"
        "${systemInfo.persistBackupDir}/repos"
      ] ++ dbHooks.paths;
      encryption = {
        mode = "repokey-blake2";
        passCommand = "cat ${config.sops.secrets."borg-nixos-pveVM/passphrase".path}";
      };
      compression = "auto,zstd";
      dateFormat = "+%Y-%m-%dT%H:%M:%S";
      extraArgs = "-v --show-rc";
      failOnWarnings = false;
      prune.keep = {
        within = "1d";
        daily = 7;
        weekly = 4;
        monthly = 3;
      };
      preHook = ''
        export START_TIME=$(${pkgs.coreutils}/bin/date +%s)
        ${dbHooks.preHook}
      '';
      inherit (dbHooks) readWritePaths;
    };
  in {
    local = base // {
      repo = "${systemInfo.persistBackupDir}/borg-${config.networking.hostName}";
      startAt = "02:00";
      postHook = ''
        ${notify} local $exitStatus
        ${dbHooks.postHook}
      '';
    };
  };

  # Central BorgBackup repository hosting
  services.borgbackup.repos = {
    m1s = {
      path = "${systemInfo.persistBackupDir}/repos/m1s";
      user = "borg";
      group = "borg";
      authorizedKeys = lib.optional (systemsConfig.m1s.borgPublicKey != "") systemsConfig.m1s.borgPublicKey;
      quota = "50G";
    };
    vps = {
      path = "${systemInfo.persistBackupDir}/repos/vps";
      user = "borg";
      group = "borg";
      authorizedKeysAppendOnly = lib.optional (systemsConfig.vps.borgPublicKey != "") systemsConfig.vps.borgPublicKey;
      quota = "30G";
    };
  };

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = systemInfo.hostIP;
    nameservers = [systemsConfig.m1s.hostIP];

    resolvconf.extraOptions = ["timeout:2"];

    interfaces.ens18 = {
      useDHCP = true;

      # Optional: Static IP configuration
      # ipv4.addresses = [
      #   {
      #     address = "192.0.2.10";
      #     prefixLength = 24;
      #   }
      # ];
    };

    # CONFIG: NixOS System Firewall Configuration
    firewall = {
      enable = true;
      allowedTCPPorts = [
        80
        443
        2222
      ];
      allowedUDPPorts = [];
    };

    # useNetworkd = false;

    networkmanager.enable = false;
  };

  # List services that you want to enable:

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    curl
    gitMinimal
    jq
    # nodejs
    # python3 # for ansible and scripting
    wget
  ];

  # Base user attributes are generated from systems/system-users.nix via systems/users-module.nix.
  # Only host-specific overrides are set here.
  # users.users

  # FIXME(garbage-collection): Enable automatic garbage collection
  # Optional: Enable automatic garbage collection
  # nix.gc = {
  #   automatic = true;
  #   dates = "weekly";
  #   options = "--delete-older-than 30d";
  # };

  # nix.settings.auto-optimise-store = true;

  # FIXME(auto-upgrade): Enable automatic system upgrades
  # Optional: Enable automatic system upgrades
  # system.autoUpgrade = {
  #   enable = true;
  #   allowReboot = false;
  # };
}
