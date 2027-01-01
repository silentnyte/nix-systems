# nix-systems

[![built with nix](https://img.shields.io/static/v1?logo=nixos&logoColor=white&label=&message=Built%20with%20Nix&color=41439a)](https://builtwithnix.org)
[![CI](https://github.com/silentnyte/nix-systems/actions/workflows/ci.yaml/badge.svg)](https://github.com/silentnyte/nix-systems/actions/workflows/ci.yaml)
[![VM Integration Tests](https://github.com/silentnyte/nix-systems/actions/workflows/integration.yaml/badge.svg)](https://github.com/silentnyte/nix-systems/actions/workflows/integration.yaml)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen.svg)](https://renovatebot.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

The central NixOS system configuration and deployment hub. This repository composes the custom system modules, Home Manager environments, rootless container stacks, and private system records into declarative target machine deployments.

See the [nix-platform README](https://github.com/silentnyte/nix-platform/blob/main/README.md) for the overall multi-repository architecture.

> [!NOTE]
> Special thanks to [Tarow](https://github.com/Tarow) for the inspiration behind this platform. Check out their `services.podman`-based projects in [Acknowledgments](#acknowledgments) below.

---

## Repository Role & Dependencies

- **Inputs**:
    - `nixpkgs` (NixOS and unstable channel).
    - [nix-modules](https://github.com/silentnyte/nix-modules/blob/main/README.md) (host-level system services).
    - [hm-modules](https://github.com/silentnyte/hm-modules/blob/main/README.md) (user environments and shared CLI tools).
    - [nix-quadlet-stacks](https://github.com/silentnyte/nix-quadlet-stacks/blob/main/README.md) (rootless Podman container stacks).
    - [sops-nix](https://github.com/Mic92/sops-nix) (runtime secret decryption).
    - [impermanence](https://github.com/nix-community/impermanence) (ephemeral root filesystem persistence).
    - `nix-private` (air-gapped registry: `system-info.nix`, `system-users.nix`, and SOPS files).
- **Outputs**:
    - `nixosConfigurations.<hostname>`: Target host builds deployed via `nh os switch` or `nixos-rebuild`.

---

## Active Host Topologies

Machine declarations reside under `systems/<hostname>/`:

| Host        | Architecture    | Primary Platform Role                                                 | Network Scope                |
| :---------- | :-------------- | :-------------------------------------------------------------------- | :--------------------------- |
| **`vps`**   | `x86_64-linux`  | Public edge reverse proxy & mesh VPN coordination                     | Public WAN / Tailscale Edge  |
| **`m1s`**   | `aarch64-linux` | Internal DNS, identity (SSO/LDAP), Git, and primary storage           | Private LAN / Tailscale Mesh |
| **`nixvm`** | `x86_64-linux`  | Telemetry aggregation, logging, dashboards, and media streaming       | Private LAN / Tailscale Mesh |
| **`wsl`**   | `x86_64-linux`  | Local development, evaluation harness, and administrative workstation | Local Workstation            |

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

    subgraph nixvm["nixvm — Telemetry & Media"]
        prometheus["Prometheus (Metrics)"]
        loki["Loki (Logs)"]
        grafana["Grafana Dashboards"]
        gatus["Gatus Status Engine"]
        homepage["Homepage Dashboard"]
        jellyfin["Jellyfin Media"]
        alloy_nixvm["Alloy Agent"]
    end

    internet(("Public Clients")) -->|HTTPS :443| traefik
    traefik <-->|Encrypted WireGuard Mesh| m1s
    traefik <-->|Encrypted WireGuard Mesh| nixvm

    nixvm <-->|OIDC Auth / LDAP| authelia
    authelia -->|User Directory| lldap
    nixvm -. "DNS Resolution" .-> blocky

    alloy_vps -->|Metrics & Logs| prometheus
    alloy_vps -->|Logs| loki
    alloy_m1s -->|Metrics & Logs| prometheus
    alloy_m1s -->|Logs| loki
    alloy_nixvm -->|Metrics & Logs| prometheus
    alloy_nixvm -->|Logs| loki
```

---

## Secret Bindings & Security Boundaries

Secret isolation follows the contract defined in [AGENTS.md §5](https://github.com/silentnyte/nix-platform/blob/main/AGENTS.md#5-sops-secrets):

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
4. **Native Container Injection**: Stacks inject bound paths as native Podman secrets via `stack-secrets`. For implementation details, see [ARCHITECTURE.md](https://github.com/silentnyte/nix-quadlet-stacks/blob/main/ARCHITECTURE.md#c-core-infrastructure-directives).

---

## Host Configuration Directory Layout

```text
nix-systems/
├── flake.nix                  # Composes flake inputs, systemsConfig, and nixosConfigurations
├── renovate-preset.json5      # Shared Renovate preset extended by all platform repositories
├── lib/
│   └── default.nix            # Platform helper functions
├── modules/
│   ├── sops/                  # System-wide SOPS loader and secret defaults
│   └── users/                 # Dynamic Unix and LDAP user provisioning
├── tests/
│   └── vm/                    # Multi-stack host profile VM tests (vps-core, hub-core)
└── systems/                   # Host-specific deployment configurations
    ├── system-common.nix      # Base NixOS configuration shared by all nodes
    ├── m1s/                   # Hardkernel ODROID-M1S (aarch64)
    ├── nixvm/                 # Proxmox VM (x86_64)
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

For guidelines on sensitive data handling, see [AGENTS.md §2](https://github.com/silentnyte/nix-platform/blob/main/AGENTS.md#2-privacy--sensitive-data-protection).

---

## Bootstrap

1. **Enter the operator devshell** (provides `nix`, `home-manager`, `git`, and SOPS tooling):
    ```fish
    nix develop /persist/storage/nix-platform/nix-systems
    ```
2. **Clone this hub alongside the peer repositories** (see the [nix-platform workspace layout](https://github.com/silentnyte/nix-platform/blob/main/README.md#0-workspace-layout)):
    ```fish
    git clone https://github.com/silentnyte/nix-systems.git
    ```
3. **Provide the private registry & operator age key**:
    - Place `nix-private` at `/persist/storage/nix-platform/nix-private` (referenced via `git+file://`).
    - Restore the operator age key at `nix-private/secrets/keys.txt` for local `sops` editing. (Target hosts decrypt runtime secrets using their SSH host key, `/etc/ssh/ssh_host_ed25519_key`, preferring the persisted state path when impermanence is enabled.)
4. **Validate before switching**:
    ```fish
    nixos-rebuild dry-build --flake .#<hostname>
    ```

---

## Deployment Commands

Deploy systems directly using `nh` or `nixos-rebuild`:

```fish
# Deploy to remote host via helper (resolves tsIP -> .local -> hostIP)
nh-remote <hostname>

# Test vps network/firewall/Tailscale changes before switching (single-path Tailscale SSH; alias: nh-vps test)
nh-remote vps test

# Or run nh directly:
nh os switch /persist/storage/nix-platform/nix-systems -H <hostname> --target-host admin@<host>

# Deploy on the local machine
nixos-rebuild switch --flake .#<hostname>

# Validate syntax and dry-build evaluation before deployment
nixos-rebuild dry-build --flake .#<hostname>

# Run host-profile VM integration tests before committing hub/stack-wiring changes (~3 min each)
timeout --kill-after=15 600 nix build .#integrationTests.x86_64-linux.vps-core --override-input nix-private path:./private --no-link --option sandbox false -L
timeout --kill-after=15 600 nix build .#integrationTests.x86_64-linux.hub-core --override-input nix-private path:./private --no-link --option sandbox false -L
```

---

## Operator Scripts (`scripts/`)

| Script                                                                                                        | Purpose                                                                                                                                                    |
| :------------------------------------------------------------------------------------------------------------ | :--------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`audit-firewall`](scripts/audit-firewall)                                                                    | Audits host nftables firewall rules and listening sockets across cluster hosts.                                                                            |
| [`audit-scan`](scripts/audit-scan)                                                                            | Static workspace scanner for flake locks, consumer counts, `*File`/surface flags, option bloat/dead options, dead comments, and markdown links (`--only`). |
| [`blocky-sync`](scripts/blocky-sync)                                                                          | Syncs generated Blocky DNS config updates without a full rebuild.                                                                                          |
| [`gen-docs`](scripts/gen-docs)                                                                                | Auto-generates module/stack `README.md` docs and syncs leaf `README.md` summary tables.                                                                    |
| [`nix-check-all`](scripts/nix-check-all)                                                                      | Runs `deadnix`, `statix`, and `nix flake check` across all platform repositories.                                                                          |
| [`sync-flakes`](scripts/sync-flakes)                                                                          | Updates `flake.lock` inputs across leaf repositories and the hub (`-l` local, `-f` full).                                                                  |
| [`nh-remote`](scripts/nh-remote)                                                                              | Deploys NixOS configurations to remote hosts via `nh`.                                                                                                     |
| [`gen-services-catalog`](scripts/gen-services-catalog)                                                        | Discovers Blocky DNS, Authelia OIDC, LLDAP groups, and dashboard imports across nodes into `services-catalog.nix`.                                         |
| [`edge-headscale-sync`](scripts/edge-headscale-sync)                                                          | Provisions declared Headscale guest users and hot-reloads `acl.json` over Tailscale SSH (`SIGHUP`) without a full rebuild.                                 |
| [`edge-ingress-gen`](scripts/edge-ingress-gen)                                                                | Discovers cluster quadlet stacks via `nix eval` to populate edge ingress configuration.                                                                    |
| [`edge-ingress-sync`](scripts/edge-ingress-sync)                                                              | Builds and hot-reloads Traefik `10-edge-ingress.yml` over Tailscale SSH without a full rebuild.                                                            |
| [`edge-frp-sync`](scripts/edge-frp-sync)                                                                      | Scrapes remote `frpc` proxy domains via `getRemoteFrpConfig` and hot-reloads `10-frp-routes.yml` over Tailscale SSH.                                       |
| [`inspect-container`](scripts/inspect-container)                                                              | Audits running rootless Podman/Docker container UIDs, mount ownership, and healthcheck status.                                                             |
| [`inspect-container-image`](scripts/inspect-container-image)                                                  | Probes container images for default user, exposed ports, tooling, and Dockerfile `HEALTHCHECK`.                                                            |
| [`llama-ctx-bench`](scripts/llama-ctx-bench)                                                                  | Sweeps `llama.cpp` context limits, KV quant types, and `mmproj` modes on GPU to report VRAM, `--fit` pass/fail, and throughput.                            |
| [`export-container-configs`](scripts/export-container-configs)                                                | Exports `/nix/store` config paths mounted in running containers to a destination directory.                                                                |
| [`pod-ps`](scripts/pod-ps) / [`pod-ips`](scripts/pod-ips) / [`pod-traefik`](scripts/pod-traefik)              | Inspects running Podman containers, IPs, and Traefik labels on a remote host via SSH.                                                                      |
| [`pull-logs`](scripts/pull-logs) / [`parse-logs`](scripts/parse-logs)                                         | Pulls remote host/container `journalctl` logs into `_logs/` and parses/deduplicates errors.                                                                |
| [`grafana-to-o2`](scripts/grafana-to-o2)                                                                      | Converts Grafana dashboard JSONs into OpenObserve dashboard JSON format.                                                                                   |
| [`git-pre-commit-privacy`](scripts/git-pre-commit-privacy) / [`install-git-hooks`](scripts/install-git-hooks) | Installs and enforces the pre-commit privacy-leak and secret-key check across all repositories.                                                            |

---

## Acknowledgments

- **[Tarow/nix-config](https://github.com/Tarow/nix-config)** — Inspiration for NixOS and Home Manager structure.
- **[Tarow/nix-podman-stacks](https://github.com/Tarow/nix-podman-stacks)** — Inspiration for rootless podman container stack integration (uses `services.podman`; this platform uses `quadlet-nix`).
- **[SEIAROTg/quadlet-nix](https://github.com/SEIAROTg/quadlet-nix)** — NixOS and Home Manager module powering rootless Podman Quadlet stacks.
