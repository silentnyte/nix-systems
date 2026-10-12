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
      ntfy = {
        tokenFile = config.sops.templates."alertmanager-ntfy-auth.yml".path;
      };
    };

    alloy = {
      enable = true;
      openobserveToken = config.sops.secrets."openobserve/admin_password_base64".path;
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      traefikBouncer = {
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
      authSecret = config.sops.secrets."dynacat/auth_secret".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."dynacat/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."dynacat/oidc_client_secret_hash".path;
      };
    };

    gatus = {
      enable = true;
      ntfyAdminToken = config.sops.secrets."ntfy/ntfy_admin_token".path;
      # extraEndpoints = [
      #   {
      #     name = "CrowdSec LAPI (m1s)";
      #     group = "Security";
      #     url = "https://crowdsec.m1s.${systemInfo.domain}/health";
      #     conditions = [
      #       "[STATUS] == 200"
      #       "[BODY].status == up"
      #     ];
      #   }
      # ];
    };

    grafana = {
      enable = true;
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
    };

    jellyfin = {
      enable = true;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."jellyfin/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."jellyfin/oidc_client_secret_hash".path;
      };
    };

    loki = {
      enable = true;
    };

    n8n = {
      enable = true;
    };

    openobserve = {
      # FIXME(openobserve): cannot enable ntfy and it is overrunning memory
      enable = false;
      enableConfigProvisioning = true;
      adminPassword = config.sops.secrets."openobserve/admin_password".path;
      adminPasswordBase64 = config.sops.secrets."openobserve/admin_password_base64".path;
      dashboards = openobserveDashboards;
      # ODIC is not available in open source
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."openobserve/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."openobserve/oidc_client_secret_hash".path;
      };
    };

    paperless = {
      enable = true;
      enableTika = true;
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
    };

    prometheus = {
      enable = true;
    };

    socket-proxy = {
      enable = true;
    };

    syncstorage-rs = {
      enable = true;
      masterSecret = config.sops.secrets."syncstorage-rs/master_secret".path;
      dbPassword = config.sops.secrets."syncstorage-rs/db_password".path;
      databaseUrl = config.sops.templates."syncstorage-rs-db-url".path;
    };

    traefik = {
      enable = true;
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
