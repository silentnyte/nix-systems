# Declarative non-NixOS Tailscale edge targets (e.g. AMP game server).
# Single source of truth for LAN IP, Tailscale IP, Headscale tags/groups, split DNS, and forwarded ports.
# Consumed by:
# - vps: systems/vps/edge-headscale.nix (Headscale ACLs, split DNS, and public WAN nftables DNAT)
# - m1s: customDNS.nix (LAN Blocky DNS) and extraDynamicConfig.nix (LAN Traefik backend)
# All tags are registered in Headscale tagOwners; the first tag is the default ACL target for edgePorts
# Tags can assigned with edgePorts.tags
{systemInfo}: {
  amp = {
    hostName = "amp.${systemInfo.domain}";
    hostIP = "192.0.2.1";
    tsIP = "100.64.0.5";
    tags = ["gameserver"];
    allowedGroups = ["gamers"];
    splitDns = [
      "404.${systemInfo.domain}"
      "p1-start.${systemInfo.domain}"
    ];
    edgePorts = [
      {
        name = "hytale";
        port = 5520;
        proto = "udp";
        mode = "tailscale";
      }
      {
        name = "minecraft-java";
        port = 25565;
        proto = "tcp";
        mode = "tailscale";
      }
      {
        name = "minecraft-bedrock";
        port = 19132;
        proto = "udp";
        mode = "tailscale";
      }
      {
        name = "satisfactory";
        port = 7777;
        proto = "both";
        mode = "tailscale";
      }
      {
        name = "satisfactory-tcp";
        port = 8888;
        proto = "tcp";
        mode = "tailscale";
      }
      {
        name = "space-engineers";
        port = 27018;
        proto = "udp";
        mode = "tailscale";
      }
      {
        name = "palworld";
        port = 8211;
        proto = "udp";
        mode = "tailscale";
      }
    ];
  };
}
