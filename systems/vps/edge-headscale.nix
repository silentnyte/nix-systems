# Generic declarative Headscale & edge port-forwarding engine for non-NixOS Tailscale targets.
#
# Reads all private topology, tags, split DNS, guest users, and forwarded ports from nix-private:
# - nix-private/edge-guests.nix  : Headscale-only guest users & ACL groups (separate from LLDAP/OIDC)
# - nix-private/edge-systems.nix : External Tailscale targets (hostIP, tsIP, tags, allowedGroups, splitDns, edgePorts)
#
# Supported `edgePorts` modes per entry:
# - "tailscale": Tailscale-only (`allowedGroups` -> target tag). Zero WAN ports or `vps` -> target access.
# - "public":    Public WAN DNAT (`ens18` -> `tsIP` via nftables `edge-nat`) + `tag:edge` & `allowedGroups` ACLs.
# - "blocked":   Disabled (documented without generating ACL or firewall rules).
#
# Fast apply (no NixOS rebuild) for edge-guests.nix or `mode = "tailscale"` ACL changes:
#   edge-headscale-sync
# Full apply (required when changing `splitDns` or `mode = "public"` WAN nftables ports):
#   nh-vps
{
  inputs,
  lib,
  systemInfo,
  ...
}:
with lib; let
  wanInterface = "ens18";
  tsInterface = "tailscale0";

  # Load optional Headscale-only guest users from nix-private/edge-guests.nix
  edgeGuestsPath = "${inputs.nix-private}/edge-guests.nix";
  edgeGuests =
    if builtins.pathExists edgeGuestsPath
    then import edgeGuestsPath
    else {};

  # Load optional external Tailscale targets from nix-private/edge-systems.nix
  edgeSystemsPath = "${inputs.nix-private}/edge-systems.nix";
  edgeSystems =
    if builtins.pathExists edgeSystemsPath
    then import edgeSystemsPath {inherit systemInfo;}
    else {};

  # Build Headscale ACL group map: { "group:<name>" = [ "<user>@" ... ]; }
  allGroupNames = unique (concatLists (mapAttrsToList (_: u: u.groups or []) edgeGuests));
  guestGroups = listToAttrs (map (
      g:
        nameValuePair "group:${g}" (
          attrNames (filterAttrs (_: u: elem g (u.groups or [])) edgeGuests)
          |> map (u: "${u}@")
        )
    )
    allGroupNames);

  validatePortEntry = sysName: e: let
    hasSingle = e ? port;
    hasRange = (e ? from) && (e ? to);
    label = e.name or "unnamed";
  in
    assert assertMsg (hasSingle != hasRange)
    "edge-systems.nix (${sysName}): edgePorts entry '${label}' must specify either `port` or both `from` and `to`.";
    assert assertMsg (elem e.proto ["tcp" "udp" "both"])
    "edge-systems.nix (${sysName}): edgePorts entry '${label}' has invalid proto '${e.proto}' (expected tcp, udp, or both).";
    assert assertMsg (elem e.mode ["tailscale" "public" "blocked"])
    "edge-systems.nix (${sysName}): edgePorts entry '${label}' has invalid mode '${e.mode}' (expected tailscale, public, or blocked)."; e;

  formatPortSpec = e:
    if e ? port
    then toString e.port
    else "${toString e.from}-${toString e.to}";

  matchesProto = proto: e: e.proto == proto || e.proto == "both";
  fmtNftSet = specs: "{ ${concatStringsSep ", " specs} }";

  # Compile per-system ACLs, tagOwners, split DNS, and nftables NAT lines
  compiledSystems =
    mapAttrsToList (
      sysName: sys: let
        tags = sys.tags or [];
        ports = map (validatePortEntry sysName) (sys.edgePorts or []);
        tsIP = sys.tsIP or null;
        splitDns = sys.splitDns or [];

        checkedTags = assert assertMsg (ports == [] || tags != [])
        "edge-systems.nix (${sysName}): `tags` must contain at least one tag when `edgePorts` is non-empty."; tags;

        primaryTag = head checkedTags;
        targetTags = e: e.tags or [(e.tag or primaryTag)];
        mkDst = entries: concatMap (e: map (t: "tag:${t}:${formatPortSpec e}") (targetTags e)) entries;

        activeAllowedGroups =
          (sys.allowedGroups or [])
          |> filter (g: (guestGroups."group:${g}" or []) != [])
          |> map (g: "group:${g}");

        tailscaleEntries = filter (e: e.mode == "tailscale" || e.mode == "public") ports;
        publicEntries = filter (e: e.mode == "public") ports;

        tsTcpEntries = filter (matchesProto "tcp") tailscaleEntries;
        tsUdpEntries = filter (matchesProto "udp") tailscaleEntries;
        pubTcpEntries = filter (matchesProto "tcp") publicEntries;
        pubUdpEntries = filter (matchesProto "udp") publicEntries;

        pubTcpSpecs = map formatPortSpec pubTcpEntries;
        pubUdpSpecs = map formatPortSpec pubUdpEntries;
      in {
        tagOwners = listToAttrs (map (t: nameValuePair "tag:${t}" ["group:admin"]) checkedTags);

        acls =
          optionals (activeAllowedGroups != []) (
            optional (tsTcpEntries != []) {
              action = "accept";
              proto = "tcp";
              src = activeAllowedGroups;
              dst = mkDst tsTcpEntries;
            }
            ++ optional (tsUdpEntries != []) {
              action = "accept";
              proto = "udp";
              src = activeAllowedGroups;
              dst = mkDst tsUdpEntries;
            }
          )
          ++ optional (pubTcpEntries != []) {
            action = "accept";
            proto = "tcp";
            src = ["tag:edge"];
            dst = mkDst pubTcpEntries;
          }
          ++ optional (pubUdpEntries != []) {
            action = "accept";
            proto = "udp";
            src = ["tag:edge"];
            dst = mkDst pubUdpEntries;
          };

        dnsExtraRecords = optionals (tsIP != null) (map (fqdn: {
            name = fqdn;
            type = "A";
            value = tsIP;
          })
          splitDns);

        # Fallback resolver satisfies Headscale's non-empty split list; Tailscale answers from extraRecords first
        dnsSplitNameservers = optionalAttrs (tsIP != null) (
          listToAttrs (map (fqdn: nameValuePair fqdn ["9.9.9.9"]) splitDns)
        );

        preroutingLines = optionals (tsIP != null) (
          optional (pubTcpSpecs != []) ''iifname "${wanInterface}" tcp dport ${fmtNftSet pubTcpSpecs} dnat to ${tsIP}''
          ++ optional (pubUdpSpecs != []) ''iifname "${wanInterface}" udp dport ${fmtNftSet pubUdpSpecs} dnat to ${tsIP}''
        );

        postroutingLines = optionals (tsIP != null) (
          optional (pubTcpSpecs != []) ''oifname "${tsInterface}" ip daddr ${tsIP} tcp dport ${fmtNftSet pubTcpSpecs} masquerade''
          ++ optional (pubUdpSpecs != []) ''oifname "${tsInterface}" ip daddr ${tsIP} udp dport ${fmtNftSet pubUdpSpecs} masquerade''
        );
      }
    )
    edgeSystems;

  allTagOwners = foldl' (acc: s: acc // s.tagOwners) {} compiledSystems;
  allAcls = concatLists (map (s: s.acls) compiledSystems);
  allDnsExtraRecords = concatLists (map (s: s.dnsExtraRecords) compiledSystems);
  allDnsSplitNameservers = foldl' (acc: s: acc // s.dnsSplitNameservers) {} compiledSystems;
  allPreroutingLines = concatLists (map (s: s.preroutingLines) compiledSystems);
  allPostroutingLines = concatLists (map (s: s.postroutingLines) compiledSystems);
  hasPublicNat = allPreroutingLines != [];
in {
  home-manager.users.vops.hmStacks.headscale = {
    # Idempotently create declared guest users in Headscale on startup (separate from LLDAP/OIDC)
    bootstrapUsers = attrNames edgeGuests;

    # Split-horizon MagicDNS for external edge targets declared in nix-private/edge-systems.nix
    dns = {
      extraRecords = allDnsExtraRecords;
      splitNameservers = allDnsSplitNameservers;
    };

    acl = {
      extraGroups = guestGroups;
      extraTagOwners = allTagOwners;
      extraRules = allAcls;
    };
  };

  # Forward ONLY `mode = "public"` WAN ports to external Tailscale targets via isolated nftables DNAT
  # (nixos-fw's `ct status dnat accept` permits only these DNAT'd flows while keeping filterForward default-drop)
  networking.nftables.tables.edge-nat = mkIf hasPublicNat {
    family = "ip";
    content = ''
      chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        ${concatStringsSep "\n        " allPreroutingLines}
      }

      chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        # Masquerade so targets route replies back through vps without needing a default or LAN subnet route
        ${concatStringsSep "\n        " allPostroutingLines}
      }
    '';
  };
}
