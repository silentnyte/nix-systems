{
  systemInfo,
  systemsConfig,
  config,
  lib,
  inputs,
  usersInfo,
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

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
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
      # openobserveToken = config.sops.secrets."openobserve/token".path;
    };

    authelia = {
      enable = true;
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
      settings = mkDefault remoteAutheliaConfig.settings;
    };

    blocky = {
      enable = true;
      settingsFile.customDNS.mapping =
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
        key = config.sops.secrets."crowdsec/bouncer_key_traefik".path;
      };
      agentUsername = config.sops.secrets."crowdsec/agent_username".path;
      agentPassword = config.sops.secrets."crowdsec/agent_password".path;
    };

    esphome = {
      enable = true;
    };

    forgejo = {
      enable = true;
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

    gatus = {
      enable = true;
    };

    homeassistant = {
      enable = true;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."homeassistant/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."homeassistant/oidc_client_secret_hash".path;
      };
      customComponents = {
        hacs = {
          version = "2.0.5";
          hash = "sha256-iMomioxH7Iydy+bzJDbZxt6BX31UkCvqhXrxYFQV8Gw=";
        };
        oidc = {
          version = "1.2.1";
          hash = "sha256-zrOc7cRcME7v7dy4d+6kSyALdyKx+3LjetOc/cauN1c=";
        };
      };
    };

    homepage = {
      enable = true;
    };

    immich = {
      enable = true;
      dbPassword = config.sops.secrets."immich/db_password".path;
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
          })
          ldapUsers;
      };
    };

    matter-server = {
      enable = true;
    };

    mosquitto = {
      enable = true;
    };

    node-red = {
      enable = true;
    };

    ntfy = {
      enable = true;
      ntfyAdminToken = config.sops.secrets."ntfy/ntfy_admin_token".path;
      ntfyAlertToken = config.sops.secrets."ntfy/ntfy_alert_token".path;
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
      internalAllowedRanges = [
        "127.0.0.1/32"
        "::1/128"
        "172.16.0.0/12"
        "${systemInfo.containerSubnet}.0/24"
        "${systemInfo.ipv4Prefix}.10.0/24"
        "${systemInfo.ulaPrefix}:10::/64" # Internal LAN ULA IPv6
        "${systemInfo.wgSubnet}.0/24" # Wireguard
        "${systemInfo.ulaPrefix}:100::/64" # Wireguard ULA IPv6
        "${systemInfo.iotSubnet}.0/24" # <-- Allow IoT VLAN
      ];
      extraDynamicConfig = lib.recursiveUpdate (import "${inputs.nix-private}/systems/m1s/extraDynamicConfig.nix" {inherit lib systemInfo;}) {
        http = {
          routers = {
            homeassistant = {
              rule = "Host(`hass.${systemInfo.domain}`)";
              service = "homeassistant";
              entryPoints = [
                "websecure"
                "websecure-internal"
              ];
              tls = {};
              middlewares = ["private-chain@file"];
            };
            matter-server = {
              rule = "Host(`matter.${systemInfo.domain}`)";
              service = "matter-server";
              entryPoints = [
                "websecure"
                "websecure-internal"
              ];
              tls = {};
              middlewares = ["private-chain@file"];
            };
          };
          services = {
            homeassistant = {
              loadBalancer = {
                servers = [
                  {url = "http://host.containers.internal:8123";}
                ];
              };
            };
            matter-server = {
              loadBalancer = {
                servers = [
                  {url = "http://host.containers.internal:5580";}
                ];
              };
            };
          };
        };
      };
      # extraDynamicConfig = outputs.nixosConfigurations.nixos-vps.config."home-manager".users.vops.hmStacks.traefik.dynamicConfigExport;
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
    };

    zwave-js-ui = {
      enable = true;
    };
  };

  virtualisation.quadlet.containers.homeassistant = {
    traefik-ext.enable = false;
    # `lib.mkForce` is intentionally required here:
    # - `stack-defaults.nix` uses `mkBefore` (priority 100) on `networks` and `addHosts` so extension modules
    #   (`socket-proxy-ext`) concatenate lists rather than overwriting `traefik-proxy`.
    # - Because Podman prohibits mixing `"host"` networking or `publishPorts` with bridge networks,
    #   host-networked containers must use `mkForce` to replace the default list instead of merging.
    containerConfig = {
      networks = lib.mkForce ["host"];
      publishPorts = lib.mkForce [];
      addHosts = lib.mkForce [
        "auth.${systemInfo.domain}:127.0.0.1"
      ];
    };
    meta = {
      subdomain = "hass";
      internalHost = "host.containers.internal";
    };
  };

  virtualisation.quadlet.containers.matter-server = {
    traefik-ext.enable = false;
    # `lib.mkForce` is intentionally required here:
    # - `stack-defaults.nix` uses `mkBefore` (priority 100) on `networks` and `addHosts` so extension modules
    #   (`socket-proxy-ext`) concatenate lists rather than overwriting `traefik-proxy`.
    # - Because Podman prohibits mixing `"host"` networking or `publishPorts` with bridge networks,
    #   host-networked containers must use `mkForce` to replace the default list instead of merging.
    containerConfig = {
      networks = lib.mkForce ["host"];
      publishPorts = lib.mkForce [];
    };
    meta = {
      internalHost = "host.containers.internal";
    };
  };

  virtualisation.quadlet.containers.blocky.containerConfig = {
    publishPorts = lib.mkForce [
      "${systemInfo.hostIP}:53:53/udp"
      "${systemInfo.hostIP}:53:53/tcp"
      "${systemInfo.iotIP}:53:53/udp"
      "${systemInfo.iotIP}:53:53/tcp"
    ];
  };
}
