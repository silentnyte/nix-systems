# nix-system-config

The central NixOS system configuration repository. This ties together the custom system modules, Home Manager configurations, and container stacks into functional machine deployments.

See the [nix-platform README](../nix-platform/README.md) for how this fits into the overall system.

---

## Repository Role & Relationships

- **Depends on**:
  - `nixpkgs` (stable NixOS 25.11 and unstable channel).
  - [nix-system-modules](../nix-system-modules/README.md) (imports system-level services).
  - [hm-modules](../hm-modules/README.md) (imports user-level environments).
  - [nix-quadlet-stacks](../nix-quadlet-stacks/README.md) (provides rootless container stacks).
  - [impermanence](https://github.com/nix-community/impermanence) (for ephemeral root setups).
  - [sops-nix](https://github.com/Mic92/sops-nix) (for runtime decryption of encrypted secrets).
- **Consumed by**:
  - Direct machine deployments. Run `nixos-rebuild switch --flake .#<hostname>` from each target host to deploy.

---

## Workspace System Topology

The deployment architecture consists of four active hosts, each serving a specific role:

1. **vps** (`192.0.2.10`): Public-facing ingress. Runs Traefik and the Pangolin identity-based access gateway. Pangolin tunnel provides application access (Immich, Home Assistant, Vaultwarden). WireGuard tunnel provides system service access (authelia, crowdsec, observe).
2. **m1s** (`192.0.2.10`): Lightweight DNS resolver and SSO authentication node. Runs Blocky DNS, Authelia SSO, and LLDAP directory services alongside core apps (Forgejo, Home Assistant, Immich, Vaultwarden).
3. **nixos-pveVM** (`192.0.2.10`): Metrics collection, log aggregation, and observability node. Runs Prometheus, Loki, Grafana, Alertmanager, and Jellyfin.
4. **wsl** (`127.0.0.1`): Local WSL machine for build and testing.

### Networking & Data Flow Diagram

```mermaid
flowchart TD
    subgraph vps["vps (192.0.2.10) — public ingress"]
        alloy_vps["Alloy Telemetry Collector"]
        traefik_vps["Traefik Ingress"]
        pangolin["Pangolin Access Gateway"]
        wg_vps["WireGuard (10.0.0.1)"]
    end

    subgraph m1s["m1s (192.0.2.10) — DNS & auth"]
        alloy_m1s["Alloy Telemetry Collector"]
        blocky["Blocky DNS Resolver"]
        authelia["Authelia SSO (auth.example.com)"]
        lldap["LLDAP User Directory"]
        ntfy["Ntfy"]
        newt["Newt"]
        ha["HomeAssitant"]
        immich["Immich"]
        vaultwarden["Vaultwarden"]
        wg_m1s["WireGuard (10.0.0.2)"]
    end

    subgraph pveVM["pveVM (192.0.2.10) — metrics & observability"]
        alloy_pveVM["Alloy Telemetry Collector"]
        loki["Loki (Logs)"]
        prometheus["Prometheus (Metrics)"]
        grafana["Grafana Dashboards"]
        alertmanager["Alertmanager"]
        jellyfin["Jellyfin"]
        wg_pveVM["WireGuard (10.0.0.3)"]
    end

    internet(("Internet")) -->|HTTPS| traefik_vps
    traefik_vps -->|routes traffic| pangolin
    pangolin -->|Tunnel| newt
    alloy_vps -->|logs-metrics| wg_vps
    wg_vps <-->|Auth Tunnel| wg_m1s
    wg_vps -->|Observe Tunnel| wg_pveVM

    %% DNS and Auth
    m1s -. "DNS resolution (Blocky)" .-> pveVM
    pveVM <-->|auth| authelia
    authelia -->|query users| lldap
    wg_m1s <-->|auth| authelia
    alloy_m1s -->|logs| loki
    alloy_m1s -->|metrics| prometheus
    newt --> ha
    newt --> immich
    newt --> vaultwarden

    %% Telemetry Collection
    alloy_pveVM -->|logs| loki
    alloy_pveVM -->|metrics| prometheus
    wg_pveVM -->|logs| loki
    wg_pveVM -->|metrics| prometheus
    grafana -->|queries| prometheus
    grafana -->|queries| loki
    grafana --> alertmanager
    alertmanager -->|alert dispatch| ntfy
```

---

## Secrets Bindings & Security Boundaries

Secret safety follows a strict architectural contract:
1. **No hard-coded secrets**: Secret files are sops-encrypted YAMLs under `secrets/`.
2. **Receiving options only**: Leaf repositories (`nix-quadlet-stacks`, `nix-system-modules`) define option inputs of type `types.path` (e.g. `cfg.dbPassword`) to receive secret paths. They never declare or import secrets themselves.
3. **Explicit binding**: The `stacks-<user>.nix` file (e.g. [systems/m1s/stacks-vops.nix](file:///persist/storage/nix-platform/nix-system-config/systems/m1s/stacks-vops.nix)) binds decrypted SOPS paths to container modules:
   ```nix
   hmStacks.immich = {
     enable = true;
     dbPassword = config.sops.secrets."immich/db_password".path;
   };
   ```
4. **Secret mapping**: `nix-quadlet-stacks` uses `stack-secrets` to provision native Podman secrets from these bound paths (see the [template secrets documentation](../nix-quadlet-stacks/quadlet-stacks/template/README.md#2-stack-secrets) for details).

---

## Host Configuration Directory Layout

```text
nix-system-config/
├── flake.nix                  # Flake entrypoint composing inputs and systems
├── lib/
│   └── default.nix            # Utility functions (getRemoteDNSConfig, etc.)
├── modules/
│   ├── sops/                  # System-wide SOPS module
│   └── users/                 # Base users configuration module
├── secrets/                   # Bound to nix-private input (SOPS YAMLs, system-info/users)
└── systems/                   # Machine configurations
    ├── system-common.nix      # Shared NixOS settings for all hosts
    ├── <hostname>/
    │   ├── configuration.nix  # Host NixOS configuration
    │   ├── home-admin.nix     # Home Manager config for admin user
    │   ├── home-vops.nix      # Home Manager config for virtualization operator
    │   └── stacks-vops.nix    # Host container stacks declaration
    └── ...
```

---

## Private Host and User Registries

To secure network topology details and user records, the repository utilizes two Nix configuration schemas provided by the `nix-private` repository input:

### 1. `system-info.nix` (Host Registry)
Acts as the single source of truth for hostnames, subdomains, network layouts, and target architectures. It exports an attribute set mapping hostnames (e.g., `m1s`, `nixos-pveVM`) to settings:
- `system`: The system architecture platform (e.g., `x86_64-linux` or `aarch64-linux`).
- `hostIP`: The private network IPv4 address.
- `domain`: The base DNS zone name.
- `subdomain`: The host-specific subdomain name.
- `adminUser`: Reference to the administrative user record.

It is imported in `flake.nix` to dynamically build the `nixosConfigurations` attribute set and in `lib/default.nix` to map routing targets.

### 2. `system-users.nix` (User Registry)
Acts as the single source of truth for system and LDAP user identities. It exports a mapping of usernames containing:
- `uid` / `gid`: Posix numerical identifiers.
- `email`: Primary contact email address.
- `displayName` / `firstName` / `lastName`: Personal naming details.
- `nixosDefaults`: Local system settings (e.g. `isNormalUser`, `linger`, `extraGroups`).
- `ldap`: LDAP-specific keys mapping the user password secret key and role groups (e.g. `lldap_admin`, `grafana_admin`, `forgejo_user`).

This registry is imported dynamically to provision NixOS Unix user accounts, Home Manager directories, and automatically bootstrap LDAP accounts in the LLDAP directory stack.

