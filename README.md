# nix-system-config

The central NixOS system configuration repository. This ties together the custom system modules, Home Manager configurations, and container stacks into functional machine deployments.

See the [nix-platform README](../README.md) for how this fits into the overall system.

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

The deployment architecture consists of dedicated host profiles declared under `systems/`:

1. **vps** (`100.64.0.3`): Public edge ingress and VPN control plane. Runs Traefik ingress proxy and Headscale mesh coordination server.
2. **m1s** (`100.64.0.1`): Core identity, internal DNS, and developer services (Hardkernel ODROID-M1S, aarch64). Runs Blocky DNS, Authelia SSO, LLDAP directory services, Forgejo git, and Ntfy.
3. **nixos-pveVM** (`100.64.0.2`): Metrics collection, log aggregation, and media streaming (Proxmox x86_64 VM). Runs Prometheus, Loki, OpenObserve, Grafana, Gatus, Homepage, and Jellyfin.
4. **nixos-pc**: Personal desktop workstation configuration.
5. **rpi**: Low-power Raspberry Pi appliance host.
6. **wsl** (`127.0.0.1`): Local Windows Subsystem for Linux workstation for testing and builds.

### Networking & Data Flow Diagram

```mermaid
flowchart TD
    subgraph vps["vps (100.64.0.3) — Edge Ingress & Control Plane"]
        traefik_vps["Traefik Edge Ingress"]
        headscale["Headscale Control Plane"]
        alloy_vps["Alloy Telemetry"]
        crowdsec_vps["CrowdSec"]
    end

    subgraph m1s["m1s (100.64.0.1) — DNS, Identity & Apps"]
        blocky["Blocky DNS Resolver"]
        authelia["Authelia SSO"]
        lldap["LLDAP Directory"]
        forgejo["Forgejo Git"]
        ntfy["Ntfy Alerts"]
        alloy_m1s["Alloy Telemetry"]
    end

    subgraph pveVM["nixos-pveVM (100.64.0.2) — Observability & Media"]
        prometheus["Prometheus (Metrics)"]
        loki["Loki (Logs)"]
        openobserve["OpenObserve Telemetry"]
        grafana["Grafana Dashboards"]
        gatus["Gatus Status Engine"]
        homepage["Homepage Dashboard"]
        jellyfin["Jellyfin Media"]
        alloy_pveVM["Alloy Telemetry"]
    end

    internet(("Internet Clients")) -->|HTTPS 443| traefik_vps
    headscale -. "Coordinates Mesh" .-> m1s
    headscale -. "Coordinates Mesh" .-> pveVM

    %% Inter-node Mesh Routing
    traefik_vps <-->|Tailscale Mesh 100.64.0.0/10| m1s
    traefik_vps <-->|Tailscale Mesh 100.64.0.0/10| pveVM

    %% Identity & DNS
    pveVM <-->|OIDC Auth / LDAP| authelia
    authelia -->|User Directory| lldap
    pveVM -. "DNS queries" .-> blocky
    vps -. "DNS queries" .-> blocky

    %% Telemetry Collection
    alloy_vps -->|Metrics & Logs| prometheus
    alloy_vps -->|Logs| loki
    alloy_m1s -->|Metrics| prometheus
    alloy_m1s -->|Logs| loki
    alloy_pveVM -->|Metrics & Logs| prometheus
    alloy_pveVM -->|Logs| loki

    grafana -->|Queries| prometheus
    grafana -->|Queries| loki
    gatus -->|Probes| traefik_vps
```

---

## Secrets Bindings & Security Boundaries

Secret safety follows a strict architectural contract:
1. **No hard-coded secrets**: Secret files are sops-encrypted YAMLs under `secrets/`.
2. **Receiving options only**: Leaf repositories (`nix-quadlet-stacks`, `nix-system-modules`) define option inputs of type `types.path` (e.g. `cfg.dbPassword`) to receive secret paths. They never declare or import secrets themselves.
3. **Explicit binding**: The `stacks-<user>.nix` file (e.g. [systems/m1s/stacks-vops.nix](systems/m1s/stacks-vops.nix)) binds decrypted SOPS paths to container modules:
   ```nix
   hmStacks.forgejo = {
     enable = true;
     dbPassword = config.sops.secrets."forgejo/db_password".path;
     secretKey = config.sops.secrets."forgejo/secret_key".path;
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

