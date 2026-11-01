{
  pkgs,
  lib,
  config,
  systemInfo,
  systemsConfig,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./disko.nix
    ./borgbackup.nix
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

  # Memory overcommit required for Redis/Valkey (Paperless task queue) background saving
  boot.kernel.sysctl = {
    "vm.overcommit_memory" = 1;
  };

  # CONFIG: Sops Secret Files
  modules.sops.sopsFiles = [
    "apps-vops/apps-apps.yaml"
    "apps-vops/oidc-apps.yaml"
    "apps-vops/apps-observe.yaml"
    "apps-vops/oidc-observe.yaml"
    "apps-vops/apps-test.yaml"
  ];

  # CONFIG: Enable NixOS System Modules
  nsModules = {
    nsNodeExporter.enable = true;

    nsPersistence.enable = true;

    # For rootless Podman to map multiple UIDs and GIDs inside a container (which is required by
    # Grafana to handle plugins, and by Jellyfin for its abc user initialization),
    # it relies on nsPodman and the setuid helper binary newuidmap (and newgidmap) on the host system
    nsPodman.enable = true;

    nsTailscale = {
      enable = true;
      loginServer = "https://hs.${systemInfo.domain}";
      trusted = false;
      extraUpFlags = ["--advertise-tags=tag:server,tag:backup-target,tag:monitoring"];
      allowedTCPPorts = [443];
      allowedUDPPorts = [];
    };
  };

  # Networking configuration
  networking = {
    inherit (systemInfo) hostName; # Use hostName from flake specialArgs
    useNetworkd = true;
    useDHCP = false;

    # gaiConfig = ''
    #   precedence ::ffff:0:0/96 100
    # '';

    nameservers = [
      systemsConfig.m1s.hostIP
      systemsConfig.m1s.hostIPv6
      # "9.9.9.9" # Fallback DNS to avoid deadlocks when m1s/blocky is down/restarting
    ];

    resolvconf.extraOptions = ["timeout:2"];

    # Resolve the Headscale control server without DNS so tailscaled can join the mesh
    # even when DNS (blocky on m1s) is unavailable.
    hosts."${systemsConfig.vps.hostIP}" = ["hs.${systemInfo.domain}"];

    # CONFIG: NixOS System Firewall Configuration
    firewall = {
      enable = true;
      allowedTCPPorts = [
        80
        443
      ];
      allowedUDPPorts = [];
    };

    networkmanager.enable = false;
  };

  systemd.network = {
    enable = true;

    networks."10-lan" = {
      matchConfig.Name = "ens18";
      address =
        [
          "${systemInfo.hostIP}/24"
        ]
        ++ lib.optional ((systemInfo.hostIPv6 or null) != null && systemInfo.hostIPv6 != "")
        "${systemInfo.hostIPv6}/64";
      gateway = [
        systemInfo.gateway
      ];
      networkConfig = {
        IPv6AcceptRA = true;
        IPv6PrivacyExtensions = "no";
      };
      ipv6AcceptRAConfig = {
        UseGateway = false;
        UseDNS = false;
      };
    };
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
  # Sops Templates for Container Environment Files (decrypted by root at system level)
  sops.templates = {
    "alertmanager-ntfy-auth.yml" = {
      content = ''
        ntfy:
          auth:
            token: "${config.sops.placeholder."ntfy/ntfy_alert_token"}"
      '';
      owner = "vops";
      group = "users";
      mode = "0440";
    };

    "syncstorage-rs-db-url" = {
      content = "postgres://syncstorage-rs_db_user:${config.sops.placeholder."syncstorage-rs/db_password"}@127.0.0.1:5432/syncstorage-rs";
      owner = "vops";
      group = "users";
      mode = "0440";
    };

    "traefik-edge-proxy-validation.yml" = {
      content = ''
        http:
          routers:
            loki-edge:
              rule: "Host(`loki.${systemInfo.domain}`) && ClientIP(`${systemsConfig.vps.tsIP}/32`) && Header(`X-Proxy-Signature`, `${config.sops.placeholder."traefik/edge_proxy_signature"}`) && (PathPrefix(`/loki/api/v1/push`) || Path(`/ready`))"
              service: "loki"
              priority: 100
              entryPoints:
                - "websecure"
                - "websecure-internal"
              tls:
                certResolver: "letsencrypt"
              middlewares:
                - "public-ratelimit@file"
                - "security-headers@file"

            prometheus-edge:
              rule: "Host(`prometheus.${systemInfo.domain}`) && ClientIP(`${systemsConfig.vps.tsIP}/32`) && Header(`X-Proxy-Signature`, `${config.sops.placeholder."traefik/edge_proxy_signature"}`) && (PathPrefix(`/api/v1/write`) || Path(`/ready`) || Path(`/-/healthy`))"
              service: "prometheus"
              priority: 100
              entryPoints:
                - "websecure"
                - "websecure-internal"
              tls:
                certResolver: "letsencrypt"
              middlewares:
                - "public-ratelimit@file"
                - "security-headers@file"
      '';
      owner = "vops";
      group = "users";
      mode = "0440";
    };
  };
}
