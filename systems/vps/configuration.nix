{
  config,
  lib,
  pkgs,
  systemInfo,
  systemsConfig,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
  ];

  # Enable unprivileged ports for use with containers
  boot.kernel.sysctl = {
    "net.ipv4.ip_unprivileged_port_start" = 0;
    "net.ipv4.ip_forward" = 1;
    "vm.overcommit_memory" = 1;
  };

  zramSwap = {
    enable = true;
    memoryPercent = 40;
    algorithm = "zstd";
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
      nsPodman.enableBtrfs = true;
      nsTailscale = {
        loginServer = "https://hs.${systemInfo.domain}";
        trusted = false;
        allowedTCPPorts = [];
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

      M1S_IP=$(getent hosts "${lib.toLower systemsConfig.m1s.hostName}.ts.${systemInfo.domain}" | ${pkgs.gawk}/bin/awk '{print $1}' || echo "100.64.0.1")
      M1S_IP="''${M1S_IP:-100.64.0.1}"
      RESOLVE_ARG=(--resolve "ntfy.${systemInfo.domain}:443:$M1S_IP")

      if [ "$STATUS" -eq 0 ]; then
        ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
          "''${RESOLVE_ARG[@]}" \
          "''${AUTH_HEADER[@]}" \
          -H "Title: BorgBackup Success: $JOB on ${config.networking.hostName}" \
          -H "Tags: white_check_mark,backup" -H "Priority: default" \
          -d "Backup job '$JOB' on ${config.networking.hostName} completed successfully in $DUR." \
          "https://ntfy.${systemInfo.domain}/alerts" || true
      else
        ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
          "''${RESOLVE_ARG[@]}" \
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
      ] ++ dbHooks.paths;
      encryption = {
        mode = "repokey-blake2";
        passCommand = "cat ${config.sops.secrets."borg-vps/passphrase".path}";
      };
      compression = "auto,zstd";
      dateFormat = "+%Y-%m-%dT%H:%M:%S";
      extraArgs = "-v --show-rc";
      failOnWarnings = false;
      preHook = ''
        export START_TIME=$(${pkgs.coreutils}/bin/date +%s)
        ${dbHooks.preHook}
      '';
      inherit (dbHooks) readWritePaths;
    };
  in {
    local = base // {
      repo = "${systemInfo.persistBackupDir}/borg-${config.networking.hostName}";
      startAt = "01:00";
      extraInitArgs = ["--storage-quota=8G"];
      prune.keep = {
        within = "1d";
        daily = 2;
      };
      postHook = ''
        ${notify} local $exitStatus
        ${dbHooks.postHook}
      '';
    };
    remote = base // {
      repo = "borg@${lib.toLower systemsConfig.nixos-pveVM.hostName}.ts.${systemInfo.domain}:.";
      environment.BORG_RSH = "ssh -i ${config.sops.secrets."borg-vps/id_ed25519".path} -o StrictHostKeyChecking=accept-new";
      startAt = "02:30";
      prune.keep = {
        within = "1d";
        daily = 7;
        weekly = 4;
        monthly = 3;
      };
      postHook = ''
        ${notify} remote $exitStatus
        ${dbHooks.postHook}
      '';
    };
  };

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    # Optional: Use with static IP configuration
    # defaultGateway = systemInfo.hostIP;
    nameservers = ["8.8.8.8" "8.8.4.4"];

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
        # 7000 # FRPS
      ];
      allowedUDPPorts = [
        # 21820 # Pangolin
        # 51820 # Pangolin
        3478 # Headscale STUN
        # 51842 # Wireguard
      ];
      extraCommands = ''
        # Drop any forwarded packets coming from the public interface (ens18) destined for private networks
        iptables -I FORWARD -i ens18 -d 10.0.0.0/8 -j DROP
        iptables -I FORWARD -i ens18 -d 172.16.0.0/12 -j DROP
        iptables -I FORWARD -i ens18 -d 192.168.0.0/16 -j DROP
      '';
    };

    # useNetworkd = false;

    networkmanager.enable = false;
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    btrfs-progs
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

  # Force Podman's rootless networking (pasta) to use the physical interface (ens18)
  # instead of host-level WireGuard (wg0), which lacks a default internet gateway.
  # Also explicitly add --map-host-loopback to work around podman/podman#28718:
  virtualisation.containers.containersConf.settings = {
    network = {
      pasta_options = [
        "-i"
        "ens18"
        "--map-host-loopback=169.254.1.2"
      ];
    };
  };

  # Route hs domain directly to local Traefik (127.0.0.1) on VPS.
  # This avoids public DNS/Cloudflare CDN proxying Headscale (which breaks Tailscale tunnels).
  networking.hosts = {
    "127.0.0.1" = [
      "hs.${systemInfo.domain}"
    ];
  };
}
