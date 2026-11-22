# Shared host address resolution helpers for nix-system-config scripts.
# Source from sibling scripts:
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   source "${SCRIPT_DIR}/lib/resolve-host.sh"

_resolve_system_info_file() {
  if [ -n "${SYSTEM_INFO_FILE:-}" ]; then
    echo "$SYSTEM_INFO_FILE"
  elif [ -n "${NH_PRIVATE:-}" ]; then
    echo "${NH_PRIVATE}/system-info.nix"
  else
    echo "${PLATFORM_DIR:-/persist/storage/nix-platform}/nix-private/system-info.nix"
  fi
}

# Normalize short host aliases to canonical nixosConfiguration names
normalize_host() {
  case "$1" in
    pve|pvevm)
      echo "nixos-pveVM"
      ;;
    *)
      echo "$1"
      ;;
  esac
}

# Probe whether TCP port 22 (SSH) is reachable on a host/IP
can_ssh() {
  local target="$1"
  timeout 1 bash -c "exec 3<>/dev/tcp/${target}/22" >/dev/null 2>&1
}

# Extract a host attribute (e.g. tsIP, hostIP) via ssh config fast-path or system-info.nix
get_system_attr() {
  local host="$1"
  local attr="$2"
  local val=""
  local sys_info_file
  sys_info_file=$(_resolve_system_info_file)

  # 1. Fast path for tsIP via ~/.ssh/config (only accept RFC 6598 Tailscale CGNAT IPs)
  if [ "$attr" = "tsIP" ] && command -v ssh >/dev/null 2>&1; then
    local ssh_host
    ssh_host=$(ssh -G "$host" 2>/dev/null | awk '/^hostname / { print $2; exit }')
    if [[ "$ssh_host" =~ ^100\.(6[4-9]|[7-9][0-9]|1[0-1][0-9]|12[0-7])\.[0-9]+\.[0-9]+$ ]]; then
      echo "$ssh_host"
      return 0
    fi
  fi

  if [ ! -f "$sys_info_file" ]; then
    return 0
  fi

  # 2. Fast awk extraction (handles both string literals and top-level let-bound string vars)
  val=$(awk -v target="$host" -v attr="$attr" '
    /^[[:space:]]*#/ { next }
    !in_target && /^[[:space:]]*[a-zA-Z0-9_-]+[[:space:]]*=[[:space:]]*"[^"]+"/ {
      match($0, /^[[:space:]]*([a-zA-Z0-9_-]+)[[:space:]]*=[[:space:]]*"([^"]+)"/, v)
      vars[v[1]] = v[2]
    }
    $0 ~ "^[[:space:]]*" target "[[:space:]]*=" { in_target=1; next }
    in_target && /^[[:space:]]*\};/ { in_target=0 }
    in_target && $0 ~ "^[[:space:]]*" attr "[[:space:]]*=" {
      if (match($0, attr "[[:space:]]*=[[:space:]]*\"([^\"]+)\"", arr)) {
        print arr[1]
        exit
      } else if (match($0, attr "[[:space:]]*=[[:space:]]*([a-zA-Z0-9_-]+)[[:space:]]*;", arr)) {
        if (arr[1] in vars) {
          print vars[arr[1]]
          exit
        }
      }
    }
  ' "$sys_info_file")

  # 3. Fallback to nix eval for computed expressions
  if [ -z "$val" ] && command -v nix >/dev/null 2>&1; then
    local flake_dir="${NH_FLAKE:-${PLATFORM_DIR:-/persist/storage/nix-platform}/nix-system-config}"
    if [ -f "${flake_dir}/flake.nix" ]; then
      val=$(nix eval --raw --impure --expr "(import ${sys_info_file} { lib = (builtins.getFlake \"path:${flake_dir}\").inputs.nixpkgs.lib; usersInfo = {}; }).${host}.${attr}" 2>/dev/null || true)
    fi
    if [ -z "$val" ]; then
      val=$(nix eval --raw --impure --expr "(import ${sys_info_file} { lib = (import <nixpkgs> {}).lib; usersInfo = {}; }).${host}.${attr}" 2>/dev/null || true)
    fi
  fi

  echo "$val"
}

# Resolve Tailscale IP directly (no LAN fallback)
resolve_ts_ip() {
  local host
  host=$(normalize_host "$1")
  get_system_attr "$host" "tsIP"
}

# Resolve host address with TCP/22 reachability fallback: tsIP -> <host>.local -> hostIP
resolve_host_ip() {
  local host
  host=$(normalize_host "$1")
  local ts_ip=""
  local host_ip=""

  # 1. Prefer Tailscale tsIP (works across LAN, WAN, and locked-down edge hosts like vps)
  ts_ip=$(get_system_attr "$host" "tsIP")
  if [ -n "$ts_ip" ] && can_ssh "$ts_ip"; then
    echo "$ts_ip"
    return 0
  fi

  # 2. First fallback: .local mDNS (recovers LAN hosts if Tailscale is down)
  if can_ssh "${host}.local"; then
    echo "${host}.local"
    return 0
  fi

  # 3. Second fallback: local hostIP from system-info.nix
  host_ip=$(get_system_attr "$host" "hostIP")
  if [ -n "$host_ip" ] && can_ssh "$host_ip"; then
    echo "$host_ip"
    return 0
  fi

  # Return best resolved address even if probes failed so ssh surfaces the real network error
  echo "${ts_ip:-$host_ip}"
}
