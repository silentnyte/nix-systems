{
  systemInfo,
  systemsConfig,
  config,
  osConfig,
  lib,
  inputs,
  outputs,
  ...
}:
with lib; let
  grafanaDashboards = myLib.getStackDashboards {
    inherit outputs;
    localHMConfig = config;
    sourceHosts = ["m1s"];
    attr = "grafanaDashboards";
  };

  openobserveDashboards = myLib.getStackDashboards {
    inherit outputs;
    localHMConfig = config;
    sourceHosts = ["m1s"];
    attr = "openobserveDashboards";
  };
in {
  imports = [
    ./dynacat-pages/m1s.nix
    ./dynacat-pages/vps.nix
  ];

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
        token = config.sops.templates."alertmanager-ntfy-auth.yml".path;
      };
    };

    alloy = {
      enable = true;
      # openobserveToken = config.sops.secrets."openobserve/token".path;
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      traefikBouncer = {
        key = config.sops.secrets."crowdsec/bouncer_key_traefik".path;
      };
      agentUsername = config.sops.secrets."crowdsec/agent_username".path;
      agentPassword = config.sops.secrets."crowdsec/agent_password".path;
      lapiHost = "crowdsec.m1s.${systemInfo.domain}";
      lapiScheme = "https";
      remoteAgent = {
        enable = true;
        lapiKey = config.sops.secrets."crowdsec/lapi_key".path;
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

    esphome = {
      enable = true;
      enableRemoteBuildServer = true;
      # secrets = config.sops.secrets."esphome/secrets".path;
      adminPassword = config.sops.secrets."esphome/admin_password".path;
    };

    gatus = {
      enable = true;
      ntfyAlertToken = config.sops.secrets."ntfy/ntfy_alert_token".path;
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
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
      # extraDynamicConfig = outputs.nixosConfigurations.vps.config."home-manager".users.vops.hmStacks.traefik.dynamicConfigExport;
      proxyValidation = {
        enable = true;
        secret = config.sops.secrets."traefik/edge_proxy_signature".path;
        edgeIP = systemsConfig.vps.tsIP;
        services = myLib.getEdgeValidationServices {
          inherit outputs systemInfo;
        };
        mtls = {
          enable = true;
          caCert = config.sops.secrets."traefik/edge_mtls_ca".path;
        };
      };
    };

    test = {
      enable = false;
      dbPassword = config.sops.secrets."test/db_password".path;
      secretEnv = config.sops.secrets."test/secret_env".path;
    };
  };

  virtualisation.quadlet.containers.esphome.meta.subdomain = "esphome-build";
}
