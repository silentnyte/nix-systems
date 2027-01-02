{
  systemInfo,
  systemsConfig,
  config,
  pkgs,
  lib,
  inputs,
  usersInfo,
  outputs,
  ...
}:
with lib; let
  remoteDnsConfig = myLib.getRemoteDNSConfig {
    inherit systemsConfig outputs systemInfo;
    sourceHosts = ["nixvm" "vps"];
    # ipOverrides = {
    #   vps = "192.0.2.1";
    # };
  };

  remoteAutheliaConfig = myLib.getRemoteAutheliaConfig {
    inherit outputs;
    sourceHosts = ["nixvm" "vps"];
  };

  remoteLldapConfig = myLib.getRemoteLldapConfig {
    inherit outputs;
    sourceHosts = ["nixvm" "vps"];
  };
in {
  # CONFIG: Safety Assertion for Domain Conflicts
  inherit (remoteDnsConfig) assertions;

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      lokiUrl = "https://loki.${systemInfo.domain}";
      prometheusUrl = "https://prometheus.${systemInfo.domain}";
      grafanaUrl = "https://grafana.${systemInfo.domain}";
      # openobserveUrl = "https://openobserve.${systemInfo.domain}";
      smtp = {
        host = "smtp.gmail.com";
        username = config.sops.secrets."smtp/username".path;
        password = config.sops.secrets."smtp/password".path;
        fromAddress = config.sops.secrets."smtp/from_address".path;
      };
    };

    alloy = {
      enable = true;
      # openobserveToken = config.sops.secrets."openobserve/telemetry_ingest_token".path;
    };

    authelia = {
      enable = true;
      sessionProvider = "redis";
      jwtSecret = config.sops.secrets."authelia/jwt_secret".path;
      sessionSecret = config.sops.secrets."authelia/session_secret".path;
      encryptionKey = config.sops.secrets."authelia/encryption_key".path;
      oidc = {
        enable = true;
        hmacSecret = config.sops.secrets."authelia/oidc_hmac_secret".path;
        jwksRsaKey = config.sops.secrets."authelia/oidc_rsa_pk".path;
        defaultClientSecret = config.sops.secrets."authelia/default_oidc_client_secret".path;
        defaultClientSecretHash = config.sops.secrets."authelia/default_oidc_client_secret_hash".path;
        inherit (remoteAutheliaConfig) clients;
      };
      accessControl.extraRuleEntries = remoteAutheliaConfig.extraRuleEntries;
      settings = mkDefault remoteAutheliaConfig.settings;
    };

    blocky = {
      enable = true;
      settings.customDNS.mapping =
        {
          "${systemInfo.domain}" = systemInfo.hostIP;
        }
        // remoteDnsConfig.mapping
        // (import "${inputs.nix-private}/systems/m1s/customDNS.nix" {inherit systemInfo systemsConfig;});
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      traefikBouncer = {
        enable = true;
        key = config.sops.secrets."crowdsec/bouncer_traefik_key".path;
      };
      agentPassword = config.sops.secrets."crowdsec/remote_agent_password".path;
      dashboardReader.password = config.sops.secrets."crowdsec/dashboard_reader_password".path;
    };

    forgejo = {
      enable = true;
      sshPort = "2222";
      adminProvisioning.adminPassword = config.sops.secrets."forgejo/admin_password".path;
      dbPassword = config.sops.secrets."forgejo/db_password".path;
      jwtSecret = config.sops.secrets."forgejo/jwt_secret".path;
      lfsJwtSecret = config.sops.secrets."forgejo/lfs_jwt_secret".path;
      secretKey = config.sops.secrets."forgejo/secret_key".path;
      internalToken = config.sops.secrets."forgejo/internal_token".path;
      actionsSecrets = {
        apiToken = config.sops.secrets."forgejo/ci_provisioner_token".path;
        orgs.home-lab = {
          NTFY_BASE_URL = pkgs.writeText "ntfy-base-url" "https://ntfy.${systemInfo.domain}";
          NTFY_TOKEN = config.sops.secrets."ntfy/alert_publisher_token".path;
          RENOVATE_TOKEN = config.sops.secrets."forgejo/dep_updater_token".path;
          RENOVATE_GITHUB_COM_TOKEN = config.sops.secrets."renovate/github_token".path;
        };
      };
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."forgejo/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."forgejo/oidc_client_secret_hash".path;
      };
    };

    gatus = {
      enable = true;
      oidc = {
        enable = true;
        clientId = "gatus-m1s";
        clientSecret = config.sops.secrets."gatus/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."gatus/oidc_client_secret_hash".path;
      };
      # Cross-host peer check: alert via local ntfy if nixvm Gatus loses comms or goes down
      extraEndpoints = [
        {
          name = "Gatus (nixvm)";
          group = "Observability";
          url = "https://gatus.nixvm.${systemInfo.domain}/health";
          conditions = [
            "[STATUS] == 200"
            "[BODY].status == UP"
          ];
          alerts = [
            {
              type = "ntfy";
              description = "\nGatus (nixvm)";
              "provider-override" = {
                topic = "alerts-urgent";
                priority = 5;
              };
            }
          ];
        }
      ];
    };

    homeassistant = {
      enable = true;
      oidc = {
        enable = true;
        # Using public PKCE client (recommended by hass-oidc-auth; avoids env-injected OIDC_CLIENT_SECRET).
        # To switch back to a confidential client, uncomment both lines below and redeploy m1s
        # (also ensure `homeassistant/oidc_client_secret{,_hash}` remain present in sops).
        # clientSecret = config.sops.secrets."homeassistant/oidc_client_secret".path;
        # clientSecretHash = config.sops.secrets."homeassistant/oidc_client_secret_hash".path;
      };
    };

    homepage = {
      enable = true;
      oidc = {
        enable = true;
        clientId = "homepage-m1s";
        authSecret = config.sops.secrets."homepage/auth_secret".path;
        clientSecret = config.sops.secrets."homepage/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."homepage/oidc_client_secret_hash".path;
      };
    };

    immich = {
      enable = true;
      machineLearning.enable = false;
      dbPassword = config.sops.secrets."immich/db_password".path;
      settings = {
        # Prefer GPU-accelerated remote ML on nixvm, falling back to local pod ML when unavailable
        machineLearning.urls = [
          "https://immich-ml.${systemInfo.domain}"
          # "http://immich-machine-learning:3003"
        ];
        # Cap local background job concurrency on 4x Cortex-A55 cores to prevent CPU starvation during bulk uploads
        job = {
          backgroundTask.concurrency = 2;
          editor.concurrency = 1;
          library.concurrency = 2;
          metadataExtraction.concurrency = 2;
          migration.concurrency = 2;
          notifications.concurrency = 2;
          search.concurrency = 2;
          sidecar.concurrency = 2;
          thumbnailGeneration.concurrency = 1;
          workflow.concurrency = 2;
        };
      };
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."immich/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."immich/oidc_client_secret_hash".path;
      };
    };

    lldap = {
      enable = true;
      adminPassword = config.sops.secrets."lldap/admin_password".path;
      jwtSecret = config.sops.secrets."lldap/jwt_secret".path;
      keySeed = config.sops.secrets."lldap/key_seed".path;
      forceUpdatePrivateKey = "false";
      forceLdapUserPassReset = "false";
      bootstrap = {
        cleanUp = true;
        inherit (remoteLldapConfig) groups;

        users = let
          ldapUsers = lib.filterAttrs (_: u: builtins.hasAttr "ldap" u) usersInfo;
        in
          lib.mapAttrs (username: user: {
            id = username;
            inherit (user) email displayName firstName lastName;
            password_file = config.sops.secrets.${user.ldap.password_secret_key}.path;
            inherit (user.ldap) groups;
            sshpubkey =
              if (user.sshPublicKey or null) != null && user.sshPublicKey != ""
              then [user.sshPublicKey]
              else null;
          })
          ldapUsers;
      };
    };

    matter-server = {
      enable = true;
      primaryInterface = "iot";
    };

    mosquitto = {
      enable = true;
      clientPasswords = config.sops.secrets."mosquitto/client_passwords".path;
    };

    node-red = {
      enable = true;
      credentialSecret = config.sops.secrets."node-red/credential_secret".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."node-red/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."node-red/oidc_client_secret_hash".path;
      };
    };

    ntfy = {
      enable = true;
      ntfyAlertToken = config.sops.secrets."ntfy/alert_publisher_token".path;
      ntfyAuthTokens = config.sops.secrets."ntfy/ntfy_auth_tokens".path;
      ntfyAuthUsers = config.sops.secrets."ntfy/ntfy_auth_users".path;
    };

    podman-exporter = {
      enable = true;
    };

    socket-proxy = {
      enable = true;
    };

    traefik = {
      enable = true;
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
      # Mirror nsTailscale.peerRules: pin only the admin workstation Tailscale /32 (never 100.64.0.0/10 or vps.tsIP)
      internalAllowedRanges = ["${systemsConfig.wsl.tsIP}/32"];
      extraDynamicConfig = import "${inputs.nix-private}/systems/m1s/extraDynamicConfig.nix" {inherit lib systemInfo;};
      proxyValidation = {
        enable = true;
        edgeIP = systemsConfig.vps.tsIP;
        services = myLib.getEdgeValidationServices {
          inherit systemInfo;
        };
        mtls = {
          enable = true;
          caCert = config.sops.secrets."traefik/edge_mtls_ca".path;
        };
      };
    };

    vaultwarden = {
      enable = true;
      adminToken = config.sops.secrets."vaultwarden/admin_token".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."vaultwarden/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."vaultwarden/oidc_client_secret_hash".path;
      };
    };

    zigbee2mqtt = {
      enable = true;
      homeassistant = true;
      serial = {
        port = "tcp://${systemInfo.iotSubnet}.158:6638";
      };
      mqtt.password = config.sops.secrets."mosquitto/iot_client_password".path;
    };

    zwave-js-ui = {
      enable = true;
      wsPort = 3000;
      serialPort = "/dev/serial/by-id/usb-0658_0200-if00";
      devices = [
        "/dev/serial/by-id/usb-0658_0200-if00:/dev/serial/by-id/usb-0658_0200-if00"
      ];
      defaultPassword = config.sops.secrets."zwave-js-ui/default_password".path;
      sessionSecret = config.sops.secrets."zwave-js-ui/session_secret".path;
      securityKeys = {
        s0Legacy = config.sops.secrets."zwave-js-ui/key_s0_legacy".path;
        s2Authenticated = config.sops.secrets."zwave-js-ui/key_s2_authenticated".path;
        s2AccessControl = config.sops.secrets."zwave-js-ui/key_s2_access_control".path;
        s2Unauthenticated = config.sops.secrets."zwave-js-ui/key_s2_unauthenticated".path;
        lrS2Authenticated = config.sops.secrets."zwave-js-ui/key_lr_s2_authenticated".path;
        lrS2AccessControl = config.sops.secrets."zwave-js-ui/key_lr_s2_access_control".path;
      };
      # mqtt = {
      #   enable = false;
      #   password = config.sops.secrets."mosquitto/iot_client_password".path;
      # };
      settings = {
        zwave.enableSoftReset = false;
      };
    };
  };

  # Deprioritize Immich CPU scheduling on m1s so bulk ingestion yields to DNS, auth, and proxy services
  virtualisation.quadlet.containers.immich-main.serviceConfig.CPUWeight = 20;
}
