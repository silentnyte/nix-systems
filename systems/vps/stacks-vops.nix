{
  systemInfo,
  config,
  ...
}:
# with lib; let
#   remoteFrpConfig = myLib.getRemoteFrpConfig {
#     inherit outputs;
#     sourceHosts = ["m1s" "nixos-pveVM"];
#   };
# in
{
  imports = [
    ./edge-ingress.nix
  ];

  # Direct telemetry endpoints to host gateway (169.254.1.2) so Alloy routes locally through Traefik
  virtualisation.quadlet.containers.alloy.containerConfig.addHosts = [
    "loki.${systemInfo.domain}:169.254.1.2"
    "prometheus.${systemInfo.domain}:169.254.1.2"
  ];

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      imageVersionPostgres = "18-alpine3.23";
      imageVersionRedisValkey = "9-alpine3.23";
      authUrl = "https://auth.${systemInfo.domain}";
      # lokiUrl = "http://192.0.2.1:3100";
      # prometheusUrl = "http://192.0.2.1:9090";
      lokiUrl = "https://loki.${systemInfo.domain}";
      prometheusUrl = "https://prometheus.${systemInfo.domain}";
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
      # lapiHost = "192.0.2.1:8080";
      # lapiScheme = "http";
      # remoteAgent = {
      #   enable = true;
      #   lapiKeyFile = config.sops.secrets."crowdsec/lapi_key".path;
      #   # lapiCertFile = ; # TODO(crowdsec): path to TLS cert
      # };
    };

    docker-socket-proxy = {
      enable = true;
      imageVersion = "v0.4.2";
    };

    frps = {
      enable = false;
      imageVersion = "v0.71.0";
      oidc.enable = true;
      vhostHTTPSPort = 8443;
      allowPorts = [];
      useHostNetwork = true;
      traefikPassthrough = {
        enable = false;
        # domains = remoteFrpConfig.domains;
      };
      # additionalPublishPorts = [
      #   "25565:25565"
      #   "8211:8211/udp"
      # ];
    };

    headscale = {
      enable = true;
      imageVersion = "v0.29.3";
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."headscale/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."headscale/oidc_client_secret_hash".path;
      };
    };

    pangolin = {
      enable = false;
      imageVersion = "postgresql-1.21.1";
      imageVersionGerbil = "1.5.0";
      domains = [
        {
          baseDomain = systemInfo.domain;
          certResolver = "letsencrypt";
          preferWildcardCert = true;
        }
      ];
      dbPassword = config.sops.secrets."pangolin/db_password".path;
      serverSecret = config.sops.secrets."pangolin/server_secret".path;
      dbConnection = config.sops.secrets."pangolin/db_connection".path;
      pangolinBadger.pluginVersion = "v1.5.0";
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."pangolin/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."pangolin/oidc_client_secret_hash".path;
      };
    };

    podman-exporter = {
      enable = true;
      imageVersion = "v1.21.2";
    };

    traefik = {
      enable = true;
      remoteExport.enable = true;
      imageVersion = "v3.7.7";
      inherit (systemInfo) domain;
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
      network.name = "traefik-proxy";
      network.subnet = "10.42.1";
      # Traefik is in the pangolin pod — docker-socket-proxy would add a second
      # network to the pod conflicting with its netns setup. Mount the Podman
      # socket directly instead (module handles the volume mount automatically).
      # useSocketProxy = false;

      internalAllowedRanges = [
        "127.0.0.1/32"
        "::1/128"
        # "192.0.2.1/16"   # Wireguard
        "100.64.0.0/10" # Tailscale
        "172.16.0.0/12"
        "192.168.0.0/16"
        "fd7a:115c:a1e0::/48" # Tailscale
      ];
    };

    wireguard = {
      enable = false;
      imageVersion = "v1.0.20260223";
      port = 51842;
      privateKeyFile = config.sops.secrets."wireguard/vps/privateKey".path;
      wgAddress = "192.0.2.1";

      # Tell the local podman network to route m1s and pveVM traffic into WireGuard
      routes = ["192.0.2.1/24" "192.0.2.1/24" "192.0.2.1/24"];

      peers = [
        {
          publicKey = config.sops.secrets."wireguard/m1s/publicKey".path;
          allowedIPs = "192.0.2.1/32, 192.0.2.1/24";
        }
        {
          publicKey = config.sops.secrets."wireguard/nixos-pveVM/publicKey".path;
          allowedIPs = "192.0.2.1/32, 192.0.2.1/24";
        }
      ];
    };
  };
}
