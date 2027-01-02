# Scoped core-infrastructure VM integration tests for nix-systems.
# Consumes `nix-quadlet-stacks.lib.mkIntegrationTest` so host hub wiring
# (`home-vops.nix`, `system-info.nix`, `edge-ingress.nix`, `lib/default.nix`)
# is tested end-to-end without booting full 20+ stack hosts.
{
  inputs,
  outputs,
  mkLib,
  usersInfo,
  systemsConfig,
}: let
  stackTestLib = inputs.nix-quadlet-stacks.lib;

  # Lightweight self-signed wildcard + mTLS dummy cert/key generator for VM tests.
  mkTestCerts = pkgs: domain: subdomain:
    pkgs.runCommand "nix-systems-vm-certs" {
      nativeBuildInputs = [pkgs.openssl];
    } ''
      mkdir -p "$out"
      openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "$out/wildcard.key" \
        -out "$out/wildcard.crt" \
        -days 30 \
        -subj "/CN=*.${domain}" \
        -addext "subjectAltName=DNS:${domain},DNS:*.${domain},DNS:*.${subdomain}.${domain}" \
        -addext "basicConstraints=critical,CA:TRUE"

      openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "$out/mtls-client.key" \
        -out "$out/mtls-client.crt" \
        -days 30 \
        -subj "/CN=vm-edge-client"
    '';

  # Common HM module providing a minimal mock `sops.secrets` attrset backed by inert files
  # and pulling in `hm-modules` + `home/home-vops.nix` with the test user's `uid`/`gid`.
  mkHubCommonModule = {mountWildcardCert ? false}: {
    lib,
    pkgs,
    osConfig ? {},
    systemInfo,
    dummySecretFile,
    dummyClientSecretHashFile,
    dummyRsaKeyFile,
    ...
  }: let
    certs = mkTestCerts pkgs systemInfo.domain systemInfo.subdomain;
    sopsSecret = path: {inherit path;};
    mockSecrets = {
      "crowdsec/remote_agent_password" = sopsSecret dummySecretFile;
      "crowdsec/dashboard_reader_password" = sopsSecret dummySecretFile;
      "crowdsec/bouncer_traefik_key" = sopsSecret dummySecretFile;
      "crowdsec/bouncer_firewall_key" = sopsSecret dummySecretFile;
      "headscale/oidc_client_secret" = sopsSecret dummySecretFile;
      "headscale/oidc_client_secret_hash" = sopsSecret dummyClientSecretHashFile;
      "traefik/cf_dns_api_token" = sopsSecret dummySecretFile;
      "traefik/edge_mtls_cert" = sopsSecret "${certs}/mtls-client.crt";
      "traefik/edge_mtls_key" = sopsSecret "${certs}/mtls-client.key";
      "traefik/edge_mtls_ca" = sopsSecret "${certs}/mtls-client.crt";
      "authelia/jwt_secret" = sopsSecret dummySecretFile;
      "authelia/session_secret" = sopsSecret dummySecretFile;
      "authelia/encryption_key" = sopsSecret dummySecretFile;
      "authelia/oidc_hmac_secret" = sopsSecret dummySecretFile;
      "authelia/oidc_rsa_pk" = sopsSecret dummyRsaKeyFile;
      "authelia/default_oidc_client_secret" = sopsSecret dummySecretFile;
      "authelia/default_oidc_client_secret_hash" = sopsSecret dummyClientSecretHashFile;
      "lldap/admin_password" = sopsSecret dummySecretFile;
      "lldap/jwt_secret" = sopsSecret dummySecretFile;
      "lldap/key_seed" = sopsSecret dummySecretFile;
      "vaultwarden/admin_token" = sopsSecret dummySecretFile;
      "vaultwarden/oidc_client_secret" = sopsSecret dummySecretFile;
      "vaultwarden/oidc_client_secret_hash" = sopsSecret dummyClientSecretHashFile;
    };
  in {
    imports = [
      inputs.hm-modules.homeManagerModules.default
      ../../home/home-vops.nix
    ];

    options.sops.secrets = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = {};
      description = "Mock sops secrets mapping for VM integration tests.";
    };

    config = {
      _module.args.vmTestCerts = certs;

      sops.secrets = mockSecrets;

      # Override base-home.nix mkDefault (1000) with priority 900 so systemInfo values from home-vops.nix win cleanly
      # without colliding, while still keeping VM-specific uid/gid/paths and primaryIPAddress.
      hmStacks.common = {
        systemName = lib.mkOverride 900 systemInfo.systemName;
        hostName = lib.mkOverride 900 systemInfo.hostName;
        subdomain = lib.mkOverride 900 systemInfo.subdomain;
        domain = lib.mkOverride 900 systemInfo.domain;
        containerSubnet = lib.mkOverride 900 systemInfo.containerSubnet;
        timeZone = lib.mkOverride 900 (
          if (osConfig.time.timeZone or null) != null
          then osConfig.time.timeZone
          else "UTC"
        );
        adminUser = lib.mapAttrs (_: lib.mkOverride 900) systemInfo.adminUser;
        hostIP = lib.mkOverride 900 (osConfig.networking.primaryIPAddress or systemInfo.hostIP);
        uid = lib.mkForce 1000;
        gid = lib.mkForce 100;
        stacksConfigDir = lib.mkForce "/home/ci/stacks/config";
        stacksDataDir = lib.mkForce "/home/ci/stacks/data";
        stacksMediaDir = lib.mkForce "/home/ci/stacks/media";
      };

      # Supply self-signed wildcard certs for hosts that don't import stackTestModules.traefik (e.g. vps-core)
      hmStacks.traefik = lib.mkIf mountWildcardCert {
        acmeChallenge = lib.mkForce "none";
        extraDynamicConfig.tls.certificates = [
          {
            certFile = "/etc/traefik/certs/wildcard.crt";
            keyFile = "/etc/traefik/certs/wildcard.key";
          }
        ];
      };

      virtualisation.quadlet.containers.traefik.containerConfig.volumes = lib.mkIf mountWildcardCert [
        "${certs}:/etc/traefik/certs:ro"
      ];
    };
  };

  mkBaseSpecialArgs = systemInfo: {
    inherit
      inputs
      outputs
      systemInfo
      systemsConfig
      usersInfo
      ;
    lib = mkLib inputs.nixpkgs.legacyPackages.${systemInfo.system};
    hmUser =
      usersInfo.vops
      // {
        uid = 1000;
        gid = 100;
      };
    unstable = inputs.nixpkgs-unstable.legacyPackages.${systemInfo.system};
  };

  # Ensure vps-core runs on x86_64-linux with hostIP/internalCIDRs set by the VM harness
  mkTestSuite = system: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    vpsInfo = systemsConfig.vps;
    hubInfo =
      systemsConfig.m1s
      // {
        inherit system;
      };
  in {
    # Full VPS edge stack (traefik + mTLS edgeIngress, crowdsec, headscale, socket-proxy, alloy, podman-exporter)
    vps-core = stackTestLib.mkIntegrationTest {
      inherit pkgs;
      name = "nix-systems-vps-core";
      extraSpecialArgs = mkBaseSpecialArgs vpsInfo;
      modules = [
        (mkHubCommonModule {mountWildcardCert = true;})
        ../../systems/vps/stacks-vops.nix
        ({lib, ...}: {
          hmStacksTests = {
            memorySize = lib.mkDefault 4096;
            diskSize = lib.mkDefault 12288;
          };
          # Headscale cannot complete live OIDC discovery against unreachable auth.<domain> in an isolated VM
          hmStacks.headscale.oidc.enable = lib.mkForce false;
          # Disable host firewall bouncer log-filter requirement inside test VM (traefik bouncer stays enabled)
          hmStacks.crowdsec.firewallBouncer.enable = lib.mkForce false;
          # Satisfy Alloy sink checks without requiring live remote nixvm Loki/Prometheus
          hmStacks.common = {
            lokiUrl = lib.mkForce "http://127.0.0.1:3100";
            prometheusUrl = lib.mkForce "http://127.0.0.1:9090";
            authUrl = lib.mkForce null;
          };
        })
      ];
      waitTimeout = 900;
    };

    # Hub core 8-stack mesh wired through `home/home-vops.nix` + `system-info.nix` / `system-users.nix`
    hub-core = stackTestLib.mkIntegrationTest {
      inherit pkgs;
      name = "nix-systems-hub-core";
      extraSpecialArgs = mkBaseSpecialArgs hubInfo;
      modules = [
        (mkHubCommonModule {mountWildcardCert = false;})
        stackTestLib.stackTestModules.traefik
        stackTestLib.stackTestModules.socket-proxy
        stackTestLib.stackTestModules.lldap
        stackTestLib.stackTestModules.authelia
        stackTestLib.stackTestModules.crowdsec
        stackTestLib.stackTestModules.gatus
        stackTestLib.stackTestModules.alloy
        stackTestLib.stackTestModules.vaultwarden
        ({lib, ...}: {
          hmStacksTests = {
            memorySize = lib.mkDefault 4096;
            diskSize = lib.mkDefault 12288;
          };
          hmStacks.traefik.domain = lib.mkForce hubInfo.domain;
        })
      ];
      waitTimeout = 900;
    };
  };
in {
  inherit mkTestSuite;
}
