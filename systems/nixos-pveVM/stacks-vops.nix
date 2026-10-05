{
  systemInfo,
  config,
  osConfig,
  lib,
  inputs,
  outputs,
  ...
}:
with lib; let
  grafanaDashboards = myLib.getGrafanaDashboards {
    inherit outputs;
    localHMConfig = config;
    sourceHosts = ["m1s"];
  };

  openobserveDashboards = myLib.getOpenObserveDashboards {
    inherit outputs;
    localHMConfig = config;
    sourceHosts = ["m1s"];
  };
in {
  # Sops Templates for Container Environment Files
  sops.templates = {
    "alertmanager-ntfy-auth.yml" = {
      content = ''
        ntfy:
          auth:
            token: "${config.sops.placeholder."ntfy/ntfy_admin_token"}"
      '';
    };

    "syncstorage-rs-db-url" = {
      content = "postgres://syncstorage-rs_db_user:${config.sops.placeholder."syncstorage-rs/db_password"}@127.0.0.1:5432/syncstorage-rs";
    };
  };

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      imageVersionPostgres = "18-alpine3.23";
      imageVersionRedisValkey = "9-alpine3.23";
      authUrl = "https://auth.${systemInfo.domain}";
      ntfyUrl = "https://ntfy.${systemInfo.domain}";
    };

    actualbudget = {
      enable = true;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."actualbudget/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."actualbudget/oidc_client_secret_hash".path;
      };
    };

    alertmanager = {
      enable = true;
      imageVersion = "v0.33.1";
      ntfy = {
        imageVersion = "1.2.1";
        tokenFile = config.sops.templates."alertmanager-ntfy-auth.yml".path;
      };
    };

    alloy = {
      enable = true;
      imageVersion = "v1.17.1";
      openobserveToken = config.sops.secrets."openobserve/admin_password_base64".path;
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      imageVersion = "v1.8.1";
      traefikBouncer = {
        pluginVersion = "v1.5.1";
        clientTrustedIPs = ["127.0.0.1/32" "192.0.2.1/16" "100.64.0.0/10" "172.16.0.0/12" "192.168.0.0/16"]; # Exclude 192.168.0.0/16 for testing
        key = config.sops.secrets."crowdsec/bouncer_key_traefik".path;
      };
      agentUsername = config.sops.secrets."crowdsec/agent_username".path;
      agentPassword = config.sops.secrets."crowdsec/agent_password".path;
      lapiHost = "crowdsec.m1s.${systemInfo.domain}";
      lapiScheme = "https";
      remoteAgent = {
        enable = true;
        lapiKeyFile = config.sops.secrets."crowdsec/lapi_key".path;
        # lapiCertFile = ; # TODO(crowdsec): path to TLS cert
      };
    };

    dynacat = {
      enable = true;
      imageVersion = "3.0.0";
      authSecret = config.sops.secrets."dynacat/auth_secret".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."dynacat/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."dynacat/oidc_client_secret_hash".path;
      };
    };

    gatus = {
      enable = true;
      imageVersion = "v5.36.0";
      ntfyAdminToken = config.sops.secrets."ntfy/ntfy_admin_token".path;
    };

    grafana = {
      enable = true;
      imageVersion = "13.1.0";
      adminPassword = config.sops.secrets."grafana/admin_password".path;
      grafanaDashboards = lib.mkIf osConfig.nsModules.nsNodeExporter.enable [
        "${inputs.nix-system-modules}/modules/nsNodeExporter/grafana-dashboard.json"
      ];
      dashboards = grafanaDashboards;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."grafana/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."grafana/oidc_client_secret_hash".path;
      };
    };

    homepage = {
      enable = true;
      imageVersion = "v1.13.2";
    };

    jellyfin = {
      enable = true;
      imageVersion = "10.11.11";
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."jellyfin/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."jellyfin/oidc_client_secret_hash".path;
      };
    };

    loki = {
      enable = true;
      imageVersion = "3.7.3";
    };

    n8n = {
      enable = true;
      imageVersion = "2.40.7";
    };

    openobserve = {
      # FIXME(openobserve): cannot enable ntfy and it is overrunning memory
      enable = false;
      enableConfigProvisioning = true;
      imageVersion = "v0.91.1";
      adminPassword = config.sops.secrets."openobserve/admin_password".path;
      adminPasswordBase64 = config.sops.secrets."openobserve/admin_password_base64".path;
      dashboards = openobserveDashboards;
      # ODIC is not available in open source
      oidc = {
        enable = true;
        imageVersionDex = "v2.45.1-alpine";
        clientSecret = config.sops.secrets."openobserve/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."openobserve/oidc_client_secret_hash".path;
      };
    };

    paperless = {
      enable = true;
      enableTika = true;
      imageVersion = "3.2.1";
      imageVersionFtp = "0.9.2";
      imageVersionTika = "3.3.1.0";
      imageVersionGotenberg = "8.37.0";
      secretKey = config.sops.secrets."paperless/secret_key".path;
      dbPassword = config.sops.secrets."paperless/db_password".path;
      adminProvisioning = {
        adminPassword = config.sops.secrets."paperless/admin_password".path;
      };
      ftp = {
        enable = true;
        ftpPassword = config.sops.secrets."paperless/ftp_password".path;
      };
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."paperless/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."paperless/oidc_client_secret_hash".path;
      };
    };

    podman-exporter = {
      enable = true;
      imageVersion = "v1.21.2";
    };

    prometheus = {
      enable = true;
      imageVersion = "v3.13.1";
    };

    socket-proxy = {
      enable = true;
      imageVersion = "1.13.1";
    };

    syncstorage-rs = {
      enable = true;
      masterSecret = config.sops.secrets."syncstorage-rs/master_secret".path;
      dbPassword = config.sops.secrets."syncstorage-rs/db_password".path;
      databaseUrl = config.sops.templates."syncstorage-rs-db-url".path;
    };

    traefik = {
      enable = true;
      imageVersion = "v3.7.7";
      inherit (systemInfo) domain;
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
      # extraDynamicConfig = outputs.nixosConfigurations.nixos-vps.config."home-manager".users.vops.hmStacks.traefik.dynamicConfigExport;
      network.name = "traefik-proxy";
      network.subnet = "10.42.3";
      internalAllowedRanges = [
        # "127.0.0.1/32"
        # "::1/128"
        # "192.0.2.1/16"   # Wireguard
        "100.64.0.0/10" # Tailscale
        "172.16.0.0/12"
        "192.168.0.0/16"
        "fd7a:115c:a1e0::/48" # Tailscale
      ];
    };

    test = {
      enable = false;
      dbPassword = config.sops.secrets."test/db_password".path;
      secretEnv = config.sops.secrets."test/secret_env".path;
    };
  };
}
