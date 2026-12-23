{
  systemInfo,
  systemsConfig,
  config,
  lib,
  inputs,
  outputs,
  ...
}:
with lib; let
  # Exclude edge-systems.nix FQDNs already published by edge-headscale.nix
  edgeSystemsPath = "${inputs.nix-private}/edge-systems.nix";
  edgeSplitDns =
    if builtins.pathExists edgeSystemsPath
    then concatLists (mapAttrsToList (_: s: s.splitDns or []) (import edgeSystemsPath {inherit systemInfo;}))
    else [];

  tailscaleSplitDns = myLib.getTailscaleSplitDNS {
    inherit systemsConfig outputs systemInfo;
    sourceHosts = ["m1s" "nixvm"];
    edgeIngressServices = config.hmStacks.traefik.edgeIngress.services;
    excludeHosts = edgeSplitDns;
  };
in {
  imports = [
    ./edge-ingress.nix
  ];

  # Direct telemetry endpoints to host gateway (169.254.1.2) so Alloy routes locally through Traefik
  virtualisation.quadlet.containers.alloy.containerConfig.addHosts = [
    "loki.${systemInfo.domain}:169.254.1.2"
    "prometheus.${systemInfo.domain}:169.254.1.2"
  ];

  # Direct auth endpoint to host gateway (169.254.1.2) so Headscale OIDC routes locally through Traefik
  virtualisation.quadlet.containers.headscale.containerConfig.addHosts = [
    "auth.${systemInfo.domain}:169.254.1.2"
  ];

  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    common = {
      authUrl = "https://auth.${systemInfo.domain}";
      lokiUrl = "https://loki.${systemInfo.domain}";
      prometheusUrl = "https://prometheus.${systemInfo.domain}";
      # grafanaUrl = "https://grafana.${systemInfo.domain}";
    };

    alloy = {
      enable = true;
      # openobserveToken = config.sops.secrets."openobserve/token".path;
    };

    crowdsec = {
      enable = true;
      acquis.enable = true;
      # firewallBouncer requires debian based version to read host journal
      imageVersion = "v1.8.1-debian";
      firewallBouncer = {
        enable = true;
        key = config.sops.secrets."crowdsec/bouncer_key_firewall".path;
      };
      traefikBouncer = {
        key = config.sops.secrets."crowdsec/bouncer_key_traefik".path;
        clientTrustedIPs = [
          "127.0.0.1/32"
          "::1/128"
          "172.16.0.0/12"
          "100.64.0.0/10"
          "fd7a:115c:a1e0::/48"
        ];
      };
      agentUsername = config.sops.secrets."crowdsec/agent_username".path;
      agentPassword = config.sops.secrets."crowdsec/agent_password".path;
      # lapiHost = "${systemsConfig.m1s.containerSubnet}.12:8080";
      # lapiScheme = "http";
      # remoteAgent = {
      #   enable = true;
      #   lapiKey = config.sops.secrets."crowdsec/lapi_key".path;
      #   # lapiCert = ; # TODO(crowdsec): path to TLS cert
      # };
    };

    headscale = {
      enable = true;
      acl.enable = true;
      # Split-horizon MagicDNS for internal-only m1s/nixvm services returning Tailscale IPs (no LAN subnet route required)
      dns = tailscaleSplitDns;
      oidc = {
        enable = true;
        clientSecret = config.sops.secrets."headscale/oidc_client_secret".path;
        clientSecretHash = config.sops.secrets."headscale/oidc_client_secret_hash".path;
      };
    };

    podman-exporter = {
      enable = true;
    };

    socket-proxy = {
      enable = true;
    };

    traefik = {
      enable = true;
      acmeChallenge = "dns";
      edgeIngress = {
        enable = true;
        proxyAuth = {
          enable = true;
          secret = config.sops.secrets."traefik/edge_proxy_signature".path;
        };
        mtls = {
          enable = true;
          clientCert = config.sops.secrets."traefik/edge_mtls_cert".path;
          clientKey = config.sops.secrets."traefik/edge_mtls_key".path;
        };
      };
      remoteExport.enable = true;
      cfDnsApiToken = config.sops.secrets."traefik/cf_dns_api_token".path;
    };
  };
}
