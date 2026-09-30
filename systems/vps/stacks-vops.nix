{
  systemInfo,
  config,
  ...
}: {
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
      imageVersion = "v1.8.1";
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

    headscale = {
      enable = true;
      imageVersion = "v0.29.3";
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."headscale/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."headscale/oidc_client_secret_hash".path;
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
  };
}
