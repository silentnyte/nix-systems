# `nix-systems/private` (Demo & CI Fixture)

This directory is a **sanitized, public-safe fixture** that mirrors the schema of the real `nix-private` repository so `nix-systems` can be evaluated, tested, and used as a reference without exposing real secrets, domains, usernames, or IP addresses.

## Purpose

- **CI validation**: GitHub Actions (`.github/workflows/ci.yaml`) overrides the `nix-private` flake input with `--override-input nix-private path:./private` to run `nix flake check` and dry-build `m1s`, `nixvm`, `vps`, and `wsl`.
- **Onboarding & template**: Documents the expected layout of `system-info.nix`, `system-users.nix`, `edge-*.nix`, per-host Nix snippets, and `secrets/` using RFC placeholder values (`example.com`, `192.0.2.0/24`, `2001:db8::/32`).

## Directory Layout

| Path | Description |
| :--- | :--- |
| `system-info.nix` | Sanitized host topology, IPs, domains, and persistence paths. |
| `system-users.nix` | Sanitized user records and LDAP group mappings. |
| `edge-guests.nix`, `edge-systems.nix` | Demo edge ingress/ACL definitions. |
| `systems/` | Per-host custom snippets (`customDNS.nix`, `extraDynamicConfig.nix`). |
| `secrets/` | SOPS-encrypted **dummy** secret files encrypted with the demo age key in `secrets/keys.txt`. Tracked in Git. |
| `decrypted/` | Local plaintext mirrors of `secrets/` for editing and re-encrypting the demo fixtures. **Gitignored** (`decrypted*`). |

## Rules

- **Never** copy real credentials, domains, usernames, SSH keys, or host IPs from `nix-private` into this directory.
- Keep all secret key paths in sync with the real `nix-private/secrets/` schema whenever new options/secrets are wired into `nix-systems`.
