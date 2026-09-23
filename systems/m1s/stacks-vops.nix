{
  systemInfo,
  config,
  lib,
  inputs,
  usersInfo,
  hmUser,
  outputs,
  ...
}:
with lib; let
  remoteDnsConfig = myLib.getRemoteDNSConfig {
    inherit inputs outputs systemInfo;
    sourceHosts = ["nixos-pveVM" "vps"];
    # ipOverrides = {
    #   vps = "192.0.2.1";
    # };
  };

  remoteAutheliaConfig = myLib.getRemoteAutheliaConfig {
    inherit outputs;
    sourceHosts = ["nixos-pveVM" "vps"];
  };

  remoteLldapConfig = myLib.getRemoteLldapConfig {
    inherit outputs;
    sourceHosts = ["nixos-pveVM" "vps"];
  };
in {
  # CONFIG: Safety Assertion for Domain Conflicts
  inherit (remoteDnsConfig) assertions;

  # Safety Assertion for LDAP Groups
  # assertions = [
  #   (lib.myLib.assertLldapGroups {
  #     users = config.hmStacks.lldap.bootstrap.users;
  #     groups = config.hmStacks.lldap.bootstrap.groups;
  #   })
  # ];

  modules.sops.extraSopsFiles = let
    # Target LDAP users that store secrets in a "users/" prefix who aren't the current runner
    extraLdapUsers =
      lib.filterAttrs (
        name: u:
          builtins.hasAttr "ldap" u
          && lib.hasPrefix "users/" u.ldap.password_secret_key
          && name != hmUser.userName
      )
      usersInfo;
  in
    lib.mapAttrsToList (name: _: "${inputs.nix-private}/home/secrets-${name}.yaml") extraLdapUsers;

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      imageVersionPostgres = "18-alpine3.23";
      imageVersionRedisValkey = "9-alpine3.23";
      lokiUrl = "https://loki.${systemInfo.domain}";
      prometheusUrl = "https://prometheus.${systemInfo.domain}";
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
      imageVersion = "v1.17.1";
      openobserveToken = config.sops.secrets."openobserve/admin_password_base64".path;
    };

    authelia = {
      enable = true;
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
        inherit (remoteAutheliaConfig) clients;
      };
      settings = mkDefault {
        identity_providers.oidc.claims_policies = remoteAutheliaConfig.settings.identity_providers.oidc.claims_policies or {};
      };
    };

    blocky = {
      enable = true;
      imageVersion = "v0.33.0";
      settingsFile.customDNS.mapping =
        {
          "${systemInfo.domain}" = systemInfo.hostIP;
        }
        // remoteDnsConfig.mapping
        // (import "${inputs.nix-private}/systems/m1s/customDNS.nix");
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      imageVersion = "v1.7.8";
      traefikBouncer = {
        enable = true;
        pluginVersion = "v1.5.1";
        clientTrustedIPs = ["127.0.0.1/32" "192.0.2.1/16" "100.64.0.0/10" "172.16.0.0/12" "192.168.0.0/16"]; # Exclude 192.168.0.0/16 for testing
        key = config.sops.secrets."crowdsec/bouncer_key_traefik".path;
      };
      agentUsername = config.sops.secrets."crowdsec/agent_username".path;
      agentPassword = config.sops.secrets."crowdsec/agent_password".path;
    };

    docker-socket-proxy = {
      enable = true;
      imageVersion = "v0.4.2";
    };

    forgejo = {
      enable = true;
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
        clientSecret = config.sops.secrets."frp-m1s/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."frp-m1s/oidc_client_secret_hash".path;
      };
      proxies = {
        vaultwarden = {
          type = "https";
          customDomains = [
            "vault.${systemInfo.domain}"
          ];
          localIP = "traefik";
          localPort = 443;
        };
        immich = {
          type = "https";
          customDomains = [
            "photos.${systemInfo.domain}"
          ];
          localIP = "traefik";
          localPort = 443;
        };
      };
    };

    gatus = {
      enable = true;
      imageVersion = "v5.36.0";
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
      enable = true;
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

    lldap = {
      enable = true;
      imageVersion = "2026-05-26-alpine-rootless";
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
          })
          ldapUsers;
      };
    };

    ntfy = {
      enable = true;
      imageVersion = "v2.26.0";
      ntfyAdminToken = config.sops.secrets."ntfy/ntfy_admin_token".path;
      ntfyAuthTokens = config.sops.secrets."ntfy/ntfy_auth_tokens".path;
      ntfyAuthUsers = config.sops.secrets."ntfy/ntfy_auth_users".path;
    };

    n8n = {
      enable = false;
      imageVersion = "2.30.4";
    };

    pangolin-newt = {
      enable = false;
      imageVersion = "1.16.0";
      pangolinEndpoint = config.sops.secrets."pangolin-m1s/pangolin_endpoint".path;
      newtId = config.sops.secrets."pangolin-m1s/newt_id".path;
      newtSecret = config.sops.secrets."pangolin-m1s/newt_secret".path;
    };

    podman-exporter = {
      enable = true;
      imageVersion = "v1.21.2";
    };

    traefik = {
      enable = true;
      imageVersion = "v3.7.7";
      inherit (systemInfo) domain;
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
      extraDynamicConfig = import "${inputs.nix-private}/systems/m1s/extraDynamicConfig.nix" {inherit lib;};
      # extraDynamicConfig = outputs.nixosConfigurations.nixos-vps.config."home-manager".users.vops.hmStacks.traefik.dynamicConfigExport;
      network.name = "traefik-proxy";
      network.subnet = "10.42.2";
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
      enable = true;
      imageVersion = "1.37.1";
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
      privateKeyFile = config.sops.secrets."wireguard/m1s/privateKey".path;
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
  };
}
