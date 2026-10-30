# nix-system-config

The central NixOS system configuration and deployment hub. This repository composes the custom system modules, Home Manager environments, rootless container stacks, and private system records into declarative target machine deployments.

See the [nix-platform README](../README.md) for the overall multi-repository architecture.

---

## Repository Role & Dependencies

- **Inputs**:
  - `nixpkgs` (NixOS 25.11 and unstable channel).
  - [nix-system-modules](../nix-system-modules/README.md) (host-level system services).
  - [hm-modules](../hm-modules/README.md) (user environments and shared CLI tools).
  - [nix-quadlet-stacks](../nix-quadlet-stacks/README.md) (rootless Podman container stacks).
  - [sops-nix](https://github.com/Mic92/sops-nix) (runtime secret decryption).
  - [impermanence](https://github.com/nix-community/impermanence) (ephemeral root filesystem persistence).
  - `nix-private` (air-gapped registry: `system-info.nix`, `system-users.nix`, and SOPS files).
- **Outputs**:
  - `nixosConfigurations.<hostname>`: Target host builds deployed via `nh os switch` or `nixos-rebuild`.

---

## Active Host Topologies

Machine declarations reside under `systems/<hostname>/`:

| Host | Architecture | Primary Platform Role | Network Scope |
| :--- | :--- | :--- | :--- |
| **`vps`** | `x86_64-linux` | Public edge reverse proxy & mesh VPN coordination | Public WAN / Tailscale Edge |
| **`m1s`** | `aarch64-linux` | Internal DNS, identity (SSO/LDAP), Git, and primary storage | Private LAN / Tailscale Mesh |
| **`nixos-pveVM`** | `x86_64-linux` | Telemetry aggregation, logging, dashboards, and media streaming | Private LAN / Tailscale Mesh |
| **`wsl`** | `x86_64-linux` | Local development, evaluation harness, and administrative workstation | Local Workstation |

```mermaid
flowchart TD
    subgraph vps["vps — Edge Ingress & VPN Coordinator"]
        traefik["Traefik Edge Ingress"]
        headscale["Headscale VPN Control Plane"]
        crowdsec["CrowdSec Security"]
        alloy_vps["Alloy Agent"]
    end

    subgraph m1s["m1s — Identity, DNS & Core Services"]
        blocky["Blocky DNS Resolver"]
        authelia["Authelia SSO (OIDC)"]
        lldap["LLDAP Directory"]
        forgejo["Forgejo Git Service"]
        ntfy["Ntfy Alerts"]
        alloy_m1s["Alloy Agent"]
    end

    subgraph pveVM["nixos-pveVM — Telemetry & Media"]
        prometheus["Prometheus (Metrics)"]
        loki["Loki (Logs)"]
        grafana["Grafana & OpenObserve"]
        gatus["Gatus Status Engine"]
        homepage["Homepage Dashboard"]
        jellyfin["Jellyfin Media"]
        alloy_pve["Alloy Agent"]
    end

    internet(("Public Clients")) -->|HTTPS :443| traefik
    traefik <-->|Encrypted WireGuard Mesh| m1s
    traefik <-->|Encrypted WireGuard Mesh| pveVM

    pveVM <-->|OIDC Auth / LDAP| authelia
    authelia -->|User Directory| lldap
    pveVM -. "DNS Resolution" .-> blocky
    vps -. "DNS Resolution" .-> blocky

    alloy_vps -->|Metrics & Logs| prometheus
    alloy_vps -->|Logs| loki
    alloy_m1s -->|Metrics & Logs| prometheus
    alloy_pve -->|Metrics & Logs| prometheus
```

---

## Secret Bindings & Security Boundaries

Secret isolation follows the contract defined in [.agents/rules/sops-secrets.md](../.agents/rules/sops-secrets.md):
1. **Zero Secret Hardcoding**: Secrets are stored exclusively in sops-encrypted YAML files.
2. **Receiving Options**: Leaf repositories define options of type `lib.types.path` (e.g. `cfg.dbPassword`) to receive secret paths.
3. **Explicit Host Bindings**: All SOPS secret paths are resolved in `systems/<host>/stacks-<user>.nix` and passed into module options:
   ```nix
   hmStacks.forgejo = {
     enable     = true;
     dbPassword = config.sops.secrets."forgejo/db_password".path;
     secretKey  = config.sops.secrets."forgejo/secret_key".path;
   };
   ```
4. **Native Container Injection**: Stacks inject bound paths as native Podman secrets via `stack-secrets`. For implementation details, see [quadlet-stacks/template/README.md](../nix-quadlet-stacks/quadlet-stacks/template/README.md#2-stack-secrets).

---

## Host Configuration Directory Layout

```text
nix-system-config/
├── flake.nix                  # Composes flake inputs, systemsConfig, and nixosConfigurations
├── lib/
│   └── default.nix            # Platform helper functions
├── modules/
│   ├── sops/                  # System-wide SOPS loader and secret defaults
│   └── users/                 # Dynamic Unix and LDAP user provisioning
└── systems/                   # Host-specific deployment configurations
    ├── system-common.nix      # Base NixOS configuration shared by all nodes
    ├── m1s/                   # Hardkernel ODROID-M1S (aarch64)
    ├── nixos-pveVM/           # Proxmox VM (x86_64)
    ├── vps/                   # Internet-facing edge VPS (x86_64)
    └── wsl/                   # Local developer environment
```

Each host folder under `systems/<hostname>/` typically contains:
- `configuration.nix`: Host-level hardware, networking, and `nsModules.*` activations.
- `home-admin.nix`: Home Manager environment for administrative user (`hmModules.*`).
- `home-vops.nix`: Environment for the rootless container operator (`vops`).
- `stacks-vops.nix`: Declarations and secret bindings for container stacks (`hmStacks.*`).

---

## Private Host & User Registries

System metadata and user records are injected via `nix-private`:
- **`system-info.nix`**: Source of truth for system architectures (`system`), host IPs (`hostIP`, `tsIP`), DNS zones (`domain`), and assigned roles. Dynamically parsed by `flake.nix` to construct `nixosConfigurations`.
- **`system-users.nix`**: Source of truth for POSIX identifiers (`uid`, `gid`), display names, emails, Unix default settings, and LDAP directory attributes.

For guidelines on sensitive data handling, see [.agents/rules/privacy-leak-prevention.md](../.agents/rules/privacy-leak-prevention.md).

---

## Deployment Commands

Deploy systems directly using `nh` or `nixos-rebuild`:

```fish
# Deploy to target host remotely via nh
nh os switch /persist/storage/nix-platform/nix-system-config --target <hostname>

# Deploy on the local machine
nixos-rebuild switch --flake .#<hostname>

# Validate syntax and dry-build evaluation before deployment
nixos-rebuild dry-build --flake .#<hostname>
```
