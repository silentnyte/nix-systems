lib: pkgs: {
  myLib = with lib; rec {
    # Flatten a nested attribute set into a single level with delimited keys
    flattenAttrs = prefix: delim: attrs:
      attrs
      |> builtins.mapAttrs (
        key: value: let
          newPrefix =
            if prefix == ""
            then key
            else "${prefix}${delim}${key}";
        in
          if builtins.isAttrs value
          then flattenAttrs newPrefix delim value
          else [newPrefix]
      )
      |> builtins.attrValues
      |> builtins.concatLists;

    # Convert YAML string to JSON (IFD warning: causes import-from-derivation)
    fromYAML = yaml:
      pkgs.runCommand "from-yaml"
      {
        inherit yaml;
        allowSubstitutes = false;
        preferLocalBuild = true;
      }
      ''
        ${pkgs.remarshal}/bin/remarshal \
          -if yaml \
          -i <(echo "$yaml") \
          -of json \
          -o $out
      ''
      |> builtins.readFile
      |> builtins.fromJSON;

    # Read a YAML file and convert to Nix value
    readYAML = path: fromYAML (builtins.readFile path);

    # Retrieve all Traefik hostnames mapped to their host's IP address from systemsConfig
    getTraefikHosts = systemsConfig: outputs: hostName: let
      hostIP = systemsConfig.${hostName}.hostIP;
      subdomain = systemsConfig.${hostName}.subdomain or "";
      domain = systemsConfig.${hostName}.domain or "example.com";
      wildcardDomain =
        if subdomain != ""
        then "*.${subdomain}.${domain}"
        else "";

      hmConfig = outputs.nixosConfigurations.${hostName}.config.home-manager.users.vops;
      containers = hmConfig.virtualisation.quadlet.containers or {};
      enabledContainers = filterAttrs (_: c: c.traefik-ext.enable or false) containers;

      traefikHost =
        if hmConfig.hmStacks.traefik.enable or false
        then ["traefik.${subdomain}.${domain}"]
        else [];

      hosts = (mapAttrsToList (_: c: c.traefik-ext.host) enabledContainers) ++ traefikHost;

      hostsMapping = lib.genAttrs hosts (_: hostIP);
    in
      if wildcardDomain != ""
      then hostsMapping // {"${wildcardDomain}" = hostIP;}
      else hostsMapping;

    # Generate Blocky DNS mapping and assert conflicts from source hosts
    getRemoteDNSConfig = {
      systemsConfig,
      outputs,
      systemInfo,
      sourceHosts,
      allowedConflicts ? [],
      ipOverrides ? {},
    }: let
      currentHostName = systemInfo.systemName;
      localDomains = getTraefikHosts systemsConfig outputs currentHostName;
      localKeys = filter (d: !hasPrefix "*" d) (builtins.attrNames localDomains);

      processSourceHost = sourceHost: let
        sourceDomains = getTraefikHosts systemsConfig outputs sourceHost;
        mappedDomains =
          if builtins.hasAttr sourceHost ipOverrides
          then lib.mapAttrs (_: _: ipOverrides.${sourceHost}) sourceDomains
          else sourceDomains;
        targetKeys = filter (d: !hasPrefix "*" d) (builtins.attrNames mappedDomains);
        conflicts = intersectLists targetKeys localKeys;
        unexpected = filter (d: !(builtins.elem d allowedConflicts)) conflicts;
        filteredDomains = filterAttrs (domain: _: !(builtins.elem domain conflicts)) mappedDomains;
      in {
        domains = filteredDomains;
        unexpectedConflicts = unexpected;
      };

      results = map processSourceHost sourceHosts;
      mergedSourceDomains = foldl recursiveUpdate {} (map (r: r.domains) results);
      allUnexpected = unique (concatLists (map (r: r.unexpectedConflicts) results));
    in {
      mapping = mergedSourceDomains;
      assertions = [
        {
          assertion = allUnexpected == [];
          message = "Unexpected domain conflict detected: The following domains are defined on both ${currentHostName} and source hosts: ${builtins.concatStringsSep ", " allUnexpected}";
        }
      ];
    };

    # Generate Headscale split-horizon MagicDNS records (`extraRecords` + `splitNameservers`)
    # for internal-only Traefik services across source hosts, returning each host's Tailscale IP.
    # Excludes public edge-ingress FQDNs and any FQDNs already published by edge-headscale.nix.
    getTailscaleSplitDNS = {
      systemsConfig,
      outputs,
      systemInfo,
      sourceHosts,
      edgeIngressServices ? {},
      excludeHosts ? [],
    }: let
      publicEdgeHosts =
        edgeIngressServices
        |> filterAttrs (_: s: (s.mode or "") == "public")
        |> mapAttrsToList (name: s: "${s.subdomain or name}.${systemInfo.domain}");

      excluded = unique (publicEdgeHosts ++ excludeHosts);

      # Extract all Host(`...`) FQDNs from a Traefik router rule (handles single or multi-Host rules)
      extractRuleHosts = rule:
        builtins.split "Host\\(`([^`]+)`\\)" rule
        |> filter builtins.isList
        |> map head;

      extractExtraRouterHosts = hostName: let
        hmConfig = outputs.nixosConfigurations.${hostName}.config.home-manager.users.vops;
        routers = hmConfig.hmStacks.traefik.extraDynamicConfig.http.routers or {};
      in
        concatLists (mapAttrsToList (_: r: extractRuleHosts (r.rule or "")) routers);

      mkHostRecords = hostName: let
        tsIP = systemsConfig.${hostName}.tsIP;
        traefikHosts = filter (h: !hasPrefix "*" h) (attrNames (getTraefikHosts systemsConfig outputs hostName));
        extraHosts = extractExtraRouterHosts hostName;
        internalHosts = filter (h: !(elem h excluded)) (unique (traefikHosts ++ extraHosts));
      in
        map (fqdn: {
          name = fqdn;
          type = "A";
          value = tsIP;
        })
        internalHosts;

      extraRecords = concatMap mkHostRecords sourceHosts;
      # Fallback resolver satisfies Headscale's non-empty split list; Tailscale answers from extraRecords first
      splitNameservers = listToAttrs (map (r: nameValuePair r.name ["9.9.9.9"]) extraRecords);
    in {
      inherit extraRecords splitNameservers;
    };

    # Retrieve all Authelia OIDC client configurations and custom settings from source hosts
    getRemoteAutheliaConfig = {
      outputs,
      sourceHosts,
    }: let
      # Get the home-manager vops config for a source host
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      # Process a single source host to extract its Authelia client configurations and access_control rules
      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        autheliaCfg = hmConfig.hmStacks.authelia or {};
        clients = autheliaCfg.oidc.clients or {};
        settings = autheliaCfg.settings or {};
        ruleEntries = autheliaCfg.accessControl.exportedRuleEntries or [];
      in {
        inherit clients settings ruleEntries;
      };

      results = map processSourceHost sourceHosts;

      # Merge all source clients
      mergedClients = foldl recursiveUpdate {} (map (r: r.clients) results);

      # Merge all source settings
      mergedSettings = foldl recursiveUpdate {} (map (r: r.settings) results);

      # Concatenate all remote authelia-ext access_control rule entries
      mergedRuleEntries = concatLists (map (r: r.ruleEntries) results);
    in {
      clients = mergedClients;
      settings = mergedSettings;
      extraRuleEntries = mergedRuleEntries;
    };

    # Retrieve all OIDC enabled stacks LLDAP bootstrap groups from source hosts
    getRemoteLldapConfig = {
      outputs,
      sourceHosts,
    }: let
      # Get the home-manager vops config for a source host
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      # Process a single source host to extract its LLDAP groups
      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        stacks = hmConfig.hmStacks or {};

        # Filter stacks that are enabled and have OIDC enabled
        enabledOidcStacks =
          filterAttrs (
            _name: cfg: (cfg.enable or false) && (cfg.oidc.enable or false)
          )
          stacks;

        # Extract groups from each enabled stack
        extractGroups = _name: cfg: let
          groups = cfg.oidc.groups or {};
          groupList = builtins.attrValues groups;
        in
          # Convert each group name to { name = {}; }
          listToAttrs (map (g: nameValuePair g {}) groupList);

        # Merge groups across all OIDC stacks on this host
        hostGroups = foldl recursiveUpdate {} (mapAttrsToList extractGroups enabledOidcStacks);
      in {
        groups = hostGroups;
      };

      results = map processSourceHost sourceHosts;

      # Merge all source groups
      mergedGroups = foldl recursiveUpdate {} (map (r: r.groups) results);
    in {
      groups = mergedGroups;
    };

    # Retrieve all FRP client proxy configurations and custom domains from source hosts
    getRemoteFrpConfig = {
      outputs,
      sourceHosts,
    }: let
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        frpcCfg = hmConfig.hmStacks.frpc or {};
        isEnabled = frpcCfg.enable or false;
        proxies =
          if isEnabled
          then frpcCfg.proxies or {}
          else {};
        domains =
          flatten (mapAttrsToList (_name: p: p.customDomains or []) proxies);
      in {
        inherit proxies domains;
      };

      results = map processSourceHost sourceHosts;

      mergedProxies = foldl recursiveUpdate {} (map (r: r.proxies) results);
      allDomains = unique (concatLists (map (r: r.domains) results));
    in {
      proxies = mergedProxies;
      domains = allDomains;
    };

    # Retrieve active edge ingress services targeting the current host from edgeHost's declarative edge-ingress.nix
    # Avoids triggering a full NixOS/HM evaluation of the edge host
    getEdgeValidationServices = {
      systemInfo,
      edgeHost ? "vps",
    }: let
      edgeIngressCfg = import ../systems/${edgeHost}/edge-ingress.nix {};
      edgeServices = edgeIngressCfg.hmStacks.traefik.edgeIngress.services or {};
      hostServices =
        filterAttrs (
          _name: svc:
            (svc.mode or "blocked") != "blocked" && (svc.node or "") == systemInfo.systemName
        )
        edgeServices;
    in
      mapAttrs (
        name: svc: {
          subdomain = svc.subdomain or name;
          extraRule = svc.extraRule or null;
        }
      )
      hostServices;

    # Retrieve all dashboards (e.g., `grafanaDashboards`, `openobserveDashboards`) from enabled stacks across local and source hosts
    getStackDashboards = {
      outputs,
      localHMConfig,
      sourceHosts,
      attr ? "grafanaDashboards",
    }: let
      collectFromStacks = stacks: let
        enabledWithDashboards =
          filterAttrs (
            _name: cfg:
              (cfg.enable or false) && (cfg ? ${attr}) && (cfg.${attr} != [])
          )
          stacks;
      in
        mapAttrs (_name: cfg: cfg.${attr}) enabledWithDashboards;

      localDashboards = collectFromStacks (localHMConfig.hmStacks or {});
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;
      results = map (sourceHost: collectFromStacks ((getSourceHM sourceHost).hmStacks or {})) sourceHosts;
    in
      foldl recursiveUpdate localDashboards results;

    # Scrapes database backup definitions from all active containers for a user/host
    getBackupDatabases = localHMConfig: let
      containers = localHMConfig.virtualisation.quadlet.containers or {};
      enabledBackups =
        filterAttrs (
          _name: c:
            c.backup-ext.enable or false
        )
        containers;

      postgresContainers =
        enabledBackups
        |> filterAttrs (_name: c: c.backup-ext.type == "postgres")
        |> mapAttrsToList (name: c: {
          inherit name;
          inherit (c.backup-ext) user;
        });

      sqliteDatabases =
        enabledBackups
        |> filterAttrs (_name: c: c.backup-ext.type == "sqlite")
        |> mapAttrsToList (
          name: c:
            map (path: {
              inherit name path;
            })
            c.backup-ext.paths
        )
        |> concatLists;
    in {
      inherit postgresContainers sqliteDatabases;
    };

    # Generates database dump scripts, paths, and hooks for BorgBackup jobs
    mkDatabaseDumpHooks = {
      pkgs,
      dumpDir,
      localHMConfig,
      user ? "vops",
      filePrefix ? "borg",
    }: let
      # Leading [A-Za-z0-9_] prevents values from being parsed as CLI flags (e.g. `podman exec -x`)
      assertIdentifier = kind: val:
        assert assertMsg (builtins.match "[A-Za-z0-9_][A-Za-z0-9_.-]*" val != null)
        "Invalid ${kind} '${val}': must match [A-Za-z0-9_][A-Za-z0-9_.-]*"; val;
      # Pattern is passed through escapeShellArg; only line breaks could still break the script
      assertDbPath = val:
        assert assertMsg (builtins.match "[^\n\r]+" val != null)
        "Invalid SQLite database path '${val}': must not contain line breaks"; val;
      # dumpDir is embedded in sqlite3 dot-command quotes, so keep it to plain path characters
      assertDumpDir = val:
        assert assertMsg (builtins.match "/[A-Za-z0-9_./-]+" val != null)
        "Invalid dumpDir '${val}': must be an absolute path matching /[A-Za-z0-9_./-]+"; val;

      safeUser = assertIdentifier "dump user" user;
      safePrefix = assertIdentifier "filePrefix" filePrefix;
      safeDumpDir = assertDumpDir dumpDir;

      dbs = getBackupDatabases localHMConfig;
      hasPostgres = dbs.postgresContainers != [];
      hasSqlite = dbs.sqliteDatabases != [];
      hasDumps = hasPostgres || hasSqlite;

      dumpScript = pkgs.writeShellScript "borg-db-dump" ''
        set -euo pipefail
        # Dumps contain full application data; keep them root-only
        umask 077
        ${pkgs.coreutils}/bin/install -d -m 0700 ${escapeShellArg safeDumpDir}
        rm -f ${escapeShellArg "${safeDumpDir}/${safePrefix}_"}*
        # No fallback UID: a wrong `user` must fail the backup, not silently skip dumps
        TARGET_UID=$(${pkgs.coreutils}/bin/id -u ${escapeShellArg safeUser})

        as_user() {
          ${pkgs.util-linux}/bin/runuser -u ${escapeShellArg safeUser} -- env XDG_RUNTIME_DIR=/run/user/"$TARGET_UID" "$@"
        }

        ${concatMapStringsSep "\n" (pg: let
            pgName = assertIdentifier "postgres container name" pg.name;
            pgUser = assertIdentifier "postgres user" pg.user;
          in ''
            # Inspect `.State.Running` directly to avoid `podman ps | grep` SIGPIPE under pipefail
            pg_state=$(as_user ${pkgs.podman}/bin/podman inspect --type container -f '{{.State.Running}}' ${escapeShellArg pgName} 2>&1 || true)
            if [ "$pg_state" = "true" ]; then
              echo "Dumping PostgreSQL container: ${pgName}..."
              as_user ${pkgs.podman}/bin/podman exec ${escapeShellArg pgName} pg_dumpall -U ${escapeShellArg pgUser} | ${pkgs.gzip}/bin/gzip -9 > ${escapeShellArg "${safeDumpDir}/${safePrefix}_postgres_${pgName}.sql.gz"}
            elif [ "$pg_state" = "false" ]; then
              echo "WARNING: PostgreSQL container ${pgName} not running; no dump created" >&2
            else
              # Surfaces podman/runtime errors (e.g. missing /run/user/UID) instead of reporting "not running"
              echo "WARNING: could not inspect PostgreSQL container ${pgName}: $pg_state" >&2
            fi
          '')
          dbs.postgresContainers}

        ${concatMapStringsSep "\n" (db: let
            dbName = assertIdentifier "sqlite container name" db.name;
            dbPath = assertDbPath db.path;
            # Literal directory before the first glob char; resolved paths must stay inside it
            dbRoot = dirOf (builtins.head (builtins.split "[*?[]" dbPath));
          in ''
            (
              # Expand globs safely with nullglob + empty IFS to avoid word-splitting
              shopt -s nullglob
              IFS=""
              pattern=${escapeShellArg dbPath}
              matches=($pattern)
              if [ ''${#matches[@]} -eq 0 ]; then
                exit 0
              fi
              root=$(${pkgs.coreutils}/bin/readlink -f -- ${escapeShellArg dbRoot})
              for f in "''${matches[@]}"; do
                # Root must not follow container-user-controlled symlinks (file or parent dir) out of the data dir
                real=$(${pkgs.coreutils}/bin/readlink -f -- "$f" || true)
                case "$real" in
                  "''${root%/}"/*) ;;
                  *)
                    echo "WARNING: skipping SQLite path resolving outside $root (or broken symlink): $f" >&2
                    continue
                    ;;
                esac
                if [ -f "$real" ]; then
                  echo "Dumping SQLite database: $f..."
                  # Sanitize basename: it is embedded in sqlite3 dot-command quotes
                  base=$(printf '%s' "$(${pkgs.coreutils}/bin/basename -- "$f")" | ${pkgs.coreutils}/bin/tr -c 'A-Za-z0-9_.-' '_')
                  out_prefix=${escapeShellArg "${safeDumpDir}/${safePrefix}_sqlite_${dbName}_"}
                  out_file="$out_prefix$base"
                  # Same basename from different globbed directories must not overwrite each other
                  n=1
                  while [ -e "$out_file" ]; do
                    out_file="''${out_prefix}''${n}_''${base}"
                    n=$((n + 1))
                  done
                  ${pkgs.sqlite}/bin/sqlite3 -cmd ".timeout 10000" "$real" ".backup '$out_file'"
                fi
              done
            )
          '')
          dbs.sqliteDatabases}
      '';
    in
      # Force argument validation even if no dumps are configured
      builtins.deepSeq [safeUser safePrefix safeDumpDir] {
        inherit hasDumps;
        dumpDir = safeDumpDir;
        filePrefix = safePrefix;
        paths = optional hasDumps safeDumpDir;
        readWritePaths = optional hasDumps safeDumpDir;
        preHook = optionalString hasDumps "${dumpScript}";
        postHook = optionalString hasDumps "rm -f ${escapeShellArg "${safeDumpDir}/${safePrefix}_"}*";
      };

    # Generates a generic ntfy notification script for batch jobs, systemd services, or hooks
    mkJobNotify = {
      pkgs,
      config,
      systemInfo,
      defaultService ? "Job",
      defaultTag ? "job",
      failurePriority ? 4,
      successPriority ? 2,
      failureTopic ? "alerts-high",
      successTopic ? "alerts-low",
      extraResolveScript ? "",
    }:
      pkgs.writeShellScript "job-notify" ''
        JOB="''${1:-task}"
        STATUS="''${2:-0}"
        TAG="''${3:-${defaultTag}}"
        SERVICE="''${4:-${defaultService}}"
        TOPIC="''${5:-}"
        START="''${START_TIME:-}"
        DUR=""
        if [ -n "$START" ]; then
          DUR=" in $(( $(date +%s) - START ))s"
        fi

        TOKEN=$(cat "${config.sops.secrets."ntfy/ntfy_alert_token".path}" 2>/dev/null || true)
        AUTH_HEADER=()
        if [ -n "$TOKEN" ]; then
          AUTH_HEADER=(-H "Authorization: Bearer $TOKEN")
        fi

        RESOLVE_ARG=()
        ${extraResolveScript}
        RESOLVE_FLAGS=()
        if [ ''${#RESOLVE_ARG[@]} -gt 0 ]; then
          RESOLVE_FLAGS=("''${RESOLVE_ARG[@]}")
        fi

        if [ "$STATUS" -eq 0 ]; then
          TARGET_TOPIC="''${TOPIC:-${successTopic}}"
          ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
            "''${RESOLVE_FLAGS[@]}" \
            "''${AUTH_HEADER[@]}" \
            -H "Title: $SERVICE/$JOB (${config.networking.hostName}): Job Succeeded" \
            -H "Tags: white_check_mark,$TAG" -H "Priority: ${toString successPriority}" \
            -d "$SERVICE job '$JOB' on ${config.networking.hostName} completed successfully$DUR." \
            "https://ntfy.${systemInfo.domain}/$TARGET_TOPIC" || true
        else
          TARGET_TOPIC="''${TOPIC:-${failureTopic}}"
          ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
            "''${RESOLVE_FLAGS[@]}" \
            "''${AUTH_HEADER[@]}" \
            -H "Title: $SERVICE/$JOB (${config.networking.hostName}): Job Failed (exit $STATUS)" \
            -H "Tags: warning,$TAG" -H "Priority: ${toString failurePriority}" \
            -d "$SERVICE job '$JOB' on ${config.networking.hostName} failed with exit code $STATUS$DUR." \
            "https://ntfy.${systemInfo.domain}/$TARGET_TOPIC" || true
        fi
      '';
  };

  # Import user configuration sets
  # userConfigs = import ./user-configs.nix lib pkgs;

  # Import user variables
  # userVars = import ./user-vars.nix lib pkgs;
}
