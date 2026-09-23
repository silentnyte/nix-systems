{
  systemInfo,
  config,
  osConfig,
  lib,
  inputs,
  usersInfo,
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
  };

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      imageVersionPostgres = "18-alpine3.23";
      imageVersionRedisValkey = "9-alpine3.23";
      authUrl = "https://auth.${systemInfo.domain}";
      ntfyUrl = "https://ntfy.${systemInfo.domain}";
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

    authelia = {
      enable = false;
      imageVersion = "4.39.20";
      sessionProvider = "redis";
      jwtSecret = config.sops.secrets."authelia/jwt_secret".path;
      sessionSecret = config.sops.secrets."authelia/session_secret".path;
      encryptionKey = config.sops.secrets."authelia/encryption_key".path;
      oidc = {
        enable = true;
        hmacSecretFile = config.sops.secrets."authelia/oidc_hmac_secret".path;
        jwksRsaKeyFile = config.sops.secrets."authelia/oidc_rsa_pk".path;
        defaultclientSecret = config.sops.secrets."authelia/default_oidc_client_secret".path;
        defaultclientSecretHash = config.sops.secrets."authelia/default_oidc_client_secret_hash".path;
      };
    };

    blocky = {
      enable = false;
      imageVersion = "v0.33.0";
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      imageVersion = "v1.7.8";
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

    docker-socket-proxy = {
      enable = true;
      imageVersion = "v0.4.2";
    };

    forgejo = {
      enable = false;
      imageVersion = "15.0.4-rootless";
      sshPort = "2222";
      adminProvisioning.password = config.sops.secrets."forgejo/admin_password".path;
      dbPassword = config.sops.secrets."forgejo/db_password".path;
      jwtSecret = config.sops.secrets."forgejo/jwt_secret".path;
      lfsJwtSecret = config.sops.secrets."forgejo/lfs_jwt_secret".path;
      secretKey = config.sops.secrets."forgejo/secret_key".path;
      internalToken = config.sops.secrets."forgejo/internal_token".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."forgejo/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."forgejo/oidc_client_secret_hash".path;
      };
    };

    frpc = {
      enable = false;
      imageVersion = "v0.71.0";
      serverAddr = "vps.${systemInfo.domain}";
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."frp-nixos-pveVM/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."frp-nixos-pveVM/oidc_client_secret_hash".path;
      };
      proxies = {
        jellyfin = {
          type = "https";
          customDomains = ["jellyfin.${systemInfo.domain}"];
          localIP = "traefik";
          localPort = 443;
        };
      };
    };

    gatus = {
      enable = true;
      imageVersion = "v5.36.0";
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

    homeassistant = {
      enable = false;
      imageVersion = "2026.7.2";
    };

    homepage = {
      enable = true;
      imageVersion = "v1.13.2";
    };

    immich = {
      enable = false;
      imageVersion = "v3.0.2";
      # imageVersionDb = "14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23";
      imageVersionDb = "18-vectorchord1.1.1-pgvector0.8.5@sha256:e0b09660f2848fc32b5fa4a58936ddf1991efa7d03b9f043ff426a39f480ab47";
      dbPassword = config.sops.secrets."immich/db_password".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."immich/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."immich/oidc_client_secret_hash".path;
      };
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

    lldap = {
      enable = false;
      imageVersion = "2026-05-26-alpine-rootless";
      adminPassword = config.sops.secrets."lldap/admin_password".path;
      jwtSecret = config.sops.secrets."lldap/jwt_secret".path;
      keySeed = config.sops.secrets."lldap/key_seed".path;
      bootstrap = {
        cleanUp = true;
        users = let
          ldapUsers = lib.filterAttrs (_: u: builtins.hasAttr "ldap" u) usersInfo;
        in
          lib.mapAttrs (username: user: {
            id = username;
            inherit (user) email displayName firstName lastName;
            password_file = config.sops.secrets.${user.ldap.password_secret_key}.path;
            inherit (user.ldap) groups;
          })
          ldapUsers;
      };
    };

    loki = {
      enable = true;
      imageVersion = "3.7.3";
    };

    navidrome = {
      enable = false;
      imageVersion = "0.63.2";
    };

    ntfy = {
      enable = false;
      imageVersion = "v2.26.0";
      ntfyAdminToken = config.sops.secrets."ntfy/ntfy_admin_token".path;
      ntfyAuthTokens = config.sops.secrets."ntfy/ntfy_auth_tokens".path;
      ntfyAuthUsers = config.sops.secrets."ntfy/ntfy_auth_users".path;
    };

    n8n = {
      enable = false;
      imageVersion = "2.30.4";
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

    otelcol-contrib = {
      enable = false;
      imageVersion = "0.156.0";
      openobserveToken = config.sops.secrets."openobserve/admin_password_base64".path;
    };

    pangolin-cli = {
      enable = false;
      imageVersion = "0.13.0";
      pangolinEndpoint = config.sops.secrets."pangolin-cli/pangolin_endpoint".path;
      clientId = config.sops.secrets."pangolin-cli/client_id".path;
      clientSecret = config.sops.secrets."pangolin-cli/client_secret".path;
    };

    pangolin-newt = {
      enable = false;
      imageVersion = "1.16.0";
      pangolinEndpoint = config.sops.secrets."pangolin-pveVM/pangolin_endpoint".path;
      newtId = config.sops.secrets."pangolin-pveVM/newt_id".path;
      newtSecret = config.sops.secrets."pangolin-pveVM/newt_secret".path;
    };

    paperless = {
      enable = false;
      imageVersion = "v2.20.15";
      imageVersionFtp = "0.9.2";
      secretKey = config.sops.secrets."paperless/secret_key".path;
      dbPassword = config.sops.secrets."paperless/db_password".path;
      adminProvisioning = {
        adminPassword = config.sops.secrets."paperless/admin_password".path;
      };
      ftp = {
        enable = true;
        ftpPassword = config.sops.secrets."paperless/ftp_password".path;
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

    vaultwarden = {
      enable = false;
      imageVersion = "1.36.0";
      adminToken = config.sops.secrets."vaultwarden/admin_token".path;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."vaultwarden/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."vaultwarden/oidc_client_secret_hash".path;
      };
    };

    wireguard = {
      enable = false;
      imageVersion = "v1.0.20260223";
      port = null;
      privateKeyFile = config.sops.secrets."wireguard/nixos-pveVM/privateKey".path;
      wgAddress = "192.0.2.1";

      # Tell the local podman network to route VPS traffic into WireGuard
      routes = ["192.0.2.1/24" "192.0.2.1/24"];

      peers = [
        {
          publicKey = config.sops.secrets."wireguard/vps/publicKey".path;
          endpoint = config.sops.secrets."wireguard/vps/endpoint".path;
          allowedIPs = "192.0.2.1/32, 192.0.2.1/24";
          persistentKeepalive = 25;
        }
      ];
    };

    test = {
      enable = false;
      dbPassword = config.sops.secrets."test/db_password".path;
      secretEnv = config.sops.secrets."test/secret_env".path;
    };
  };
}
