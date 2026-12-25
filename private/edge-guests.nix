# Declarative Headscale-only guest users (external friends / game players).
# Kept strictly separate from system-users.nix: never provisioned in LLDAP, Authelia, or OS accounts.
#
# Each attribute key is a Headscale username (lowercase [a-z0-9._-]+).
# `groups` maps the user into Headscale ACL groups (e.g. "gamers" -> "group:gamers").
#
# After adding a user, push without a full NixOS rebuild via:
#   sync-headscale
# Then generate a single-use pre-auth key for their device:
#   ssh vps-vops "podman exec headscale headscale preauthkeys create --user <id> --expiration 1h"
{
  guest = {
    groups = ["gamers"];
  };
}
