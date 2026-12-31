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

  m1sTelemetryNetworks =
    ["${systemsConfig.m1s.hostIP}/32"]
    ++ optional ((systemsConfig.m1s.hostIPv6 or null) != null) "${systemsConfig.m1s.hostIPv6}/128";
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
      smtp = {
        host = "smtp.gmail.com";
        username = config.sops.secrets."smtp/username".path;
        password = config.sops.secrets."smtp/password".path;
        fromAddress = config.sops.secrets."smtp/from_address".path;
      };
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

    forgejo-runner = {
      enable = true;
      instanceUrl = "https://git.${systemInfo.domain}";
      uuid = config.sops.secrets."forgejo-runner/uuid".path;
      token = config.sops.secrets."forgejo-runner/token".path;
    };

    gatus = {
      enable = true;
      ntfyAlertToken = config.sops.secrets."ntfy/ntfy_alert_token".path;
      oidc = {
        enable = true;
        clientId = "gatus-nixvm";
        clientSecret = config.sops.secrets."gatus/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."gatus/oidc_client_secret_hash".path;
      };
      # Cross-host peer check: email if m1s Gatus loses comms or goes down (ntfy also lives on m1s)
      extraEndpoints = [
        {
          name = "Gatus (m1s)";
          group = "Observability";
          url = "https://gatus.m1s.${systemInfo.domain}/health";
          conditions = [
            "[STATUS] == 200"
            "[BODY].status == UP"
          ];
          alerts = [
            {
              type = "email";
              description = "\nGatus (m1s)";
            }
          ];
        }
      ];
    };

    grafana = {
      enable = true;
      adminPassword = config.sops.secrets."grafana/admin_password".path;
      grafanaDashboards = lib.mkIf (osConfig.nsModules.nsNodeExporter.enable or false) [
        "${inputs.nix-modules}/modules/nsNodeExporter/grafana_metrics_dashboard.json"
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
      oidc = {
        enable = true;
        clientId = "homepage-nixvm";
        authSecret = config.sops.secrets."homepage/auth_secret".path;
        clientSecret = config.sops.secrets."homepage/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."homepage/oidc_client_secret_hash".path;
      };
    };

    immich = {
      enable = true;
      mlOnly = true;
      machineLearning = {
        # Intel Alder Lake-UP3 Iris Xe iGPU passed through to nixvm
        backend = "openvino";
        devices = ["/dev/dri:/dev/dri"];
      };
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
      enable = false;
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
      # Mirror nsTailscale.peerRules: pin only the admin workstation Tailscale /32 (never 100.64.0.0/10 or vps.tsIP)
      internalAllowedRanges = ["${systemsConfig.wsl.tsIP}/32"];
      proxyValidation = {
        enable = true;
        edgeIP = systemsConfig.vps.tsIP;
        services =
          lib.recursiveUpdate
          (myLib.getEdgeValidationServices {
            inherit systemInfo;
          })
          {
            # Machine-to-machine telemetry pushes authenticate via mTLS only (Alloy cannot follow Authelia redirects)
            loki.skipMiddlewares = ["authelia"];
            prometheus.skipMiddlewares = ["authelia"];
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

  # Allow m1s Alloy telemetry pushes over LAN without Authelia session cookies (pinned to m1s IPs + POST push paths)
  virtualisation.quadlet.containers = {
    loki.authelia-ext.rules = [
      {
        policy = "bypass";
        methods = ["POST"];
        networks = m1sTelemetryNetworks;
        resources = ["^/loki/api/v1/push$"];
      }
    ];
    prometheus.authelia-ext.rules = [
      {
        policy = "bypass";
        methods = ["POST"];
        networks = m1sTelemetryNetworks;
        resources = ["^/api/v1/write$"];
      }
    ];
  };
}
