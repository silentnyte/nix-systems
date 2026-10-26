lib: pkgs: {
  myLib = with lib; rec {
    # Create a conditional merge
    mkIfElse = p: yes: no:
      mkMerge [
        (mkIf p yes)
        (mkIf (!p) no)
      ];

    # Read subdirectories containing a default.nix file
    readSubdirs = basePath:
      builtins.concatMap (
        name:
          if builtins.pathExists (basePath + "/${name}/default.nix")
          then [(basePath + "/${name}")]
          else []
      ) (builtins.attrNames (builtins.readDir basePath));

    # Recursively merge a list of attribute sets
    recursiveMerge = attrList: let
      f = attrPath:
        zipAttrsWith (
          n: values:
            if tail values == []
            then head values
            else if all isList values
            then unique (concatLists values)
            else if all isAttrs values
            then f (attrPath ++ [n]) values
            else last values
        );
    in
      f [] attrList;

    # Enable a list of modules by setting { enable = true; }
    enableModules = moduleNames:
      moduleNames
      |> (builtins.map (m: {
        name = m;
        value = {
          enable = true;
        };
      }))
      |> builtins.listToAttrs;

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

    # Generate an assertion to verify all LDAP groups assigned to users exist
    assertLldapGroups = {
      users, # config.hmStacks.lldap.bootstrap.users
      groups, # config.hmStacks.lldap.bootstrap.groups
      builtinGroups ? ["lldap_admin" "lldap_strict_readonly"],
    }: let
      definedGroups = builtins.attrNames groups;

      # Identify missing groups for each user
      userMissingGroups =
        lib.mapAttrs (
          _name: user:
            filter (g: !(builtins.elem g definedGroups) && !(builtins.elem g builtinGroups)) (user.groups or [])
        )
        users;

      # Filter to only users with missing groups
      usersWithIssues = lib.filterAttrs (_name: missing: missing != []) userMissingGroups;

      # Format error message lines for each user
      messageParts =
        lib.mapAttrsToList (
          name: missing: "${name}: ${builtins.concatStringsSep ", " missing}"
        )
        usersWithIssues;
    in {
      assertion = usersWithIssues == {};
      message = "The following users have LDAP groups assigned that are not defined in lldap.bootstrap.groups:\n  - ${builtins.concatStringsSep "\n  - " messageParts}";
    };

    # Retrieve all Traefik hostnames mapped to their host's IP address from system-info.nix in nix-private
    getTraefikHosts = inputs: outputs: hostName: let
      usersInfo = import "${inputs.nix-private}/system-users.nix" {inherit lib;};
      systemsConfig = import "${inputs.nix-private}/system-info.nix" {inherit lib usersInfo;};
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
      inputs,
      outputs,
      systemInfo,
      sourceHosts,
      allowedConflicts ? [],
      ipOverrides ? {},
    }: let
      currentHostName = systemInfo.systemName;
      localDomains = getTraefikHosts inputs outputs currentHostName;
      localKeys = filter (d: !hasPrefix "*" d) (builtins.attrNames localDomains);

      processSourceHost = sourceHost: let
        sourceDomains = getTraefikHosts inputs outputs sourceHost;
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

    # Retrieve all Authelia OIDC client configurations and custom settings from source hosts
    getRemoteAutheliaConfig = {
      outputs,
      sourceHosts,
    }: let
      # Get the home-manager vops config for a source host
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      # Process a single source host to extract its Authelia client configurations
      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        autheliaCfg = hmConfig.hmStacks.authelia or {};
        clients = autheliaCfg.oidc.clients or {};
        settings = autheliaCfg.settings or {};
      in {
        inherit clients settings;
      };

      results = map processSourceHost sourceHosts;

      # Merge all source clients
      mergedClients = foldl recursiveUpdate {} (map (r: r.clients) results);

      # Merge all source settings
      mergedSettings = foldl recursiveUpdate {} (map (r: r.settings) results);
    in {
      clients = mergedClients;
      settings = mergedSettings;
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

    # Retrieve all Grafana dashboards from enabled stacks across local and source hosts
    getGrafanaDashboards = {
      outputs,
      localHMConfig,
      sourceHosts,
    }: let
      # Get local dashboards
      localStacks = localHMConfig.hmStacks or {};
      localEnabledWithDashboards =
        filterAttrs (
          _name: cfg:
            (cfg.enable or false) && (cfg ? grafanaDashboards) && (cfg.grafanaDashboards != [])
        )
        localStacks;
      localDashboards = mapAttrs (_name: cfg: cfg.grafanaDashboards) localEnabledWithDashboards;

      # Get source host dashboards
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        stacks = hmConfig.hmStacks or {};
        enabledWithDashboards =
          filterAttrs (
            _name: cfg:
              (cfg.enable or false) && (cfg ? grafanaDashboards) && (cfg.grafanaDashboards != [])
          )
          stacks;
      in
        mapAttrs (_name: cfg: cfg.grafanaDashboards) enabledWithDashboards;

      results = map processSourceHost sourceHosts;
    in
      foldl recursiveUpdate localDashboards results;

    # Retrieve all OpenObserve dashboards from enabled stacks across local and source hosts
    getOpenObserveDashboards = {
      outputs,
      localHMConfig,
      sourceHosts,
    }: let
      # Get local dashboards
      localStacks = localHMConfig.hmStacks or {};
      localEnabledWithDashboards =
        filterAttrs (
          _name: cfg:
            (cfg.enable or false) && (cfg ? openobserveDashboards) && (cfg.openobserveDashboards != [])
        )
        localStacks;
      localDashboards = mapAttrs (_name: cfg: cfg.openobserveDashboards) localEnabledWithDashboards;

      # Get source host dashboards
      getSourceHM = sourceHost:
        outputs.nixosConfigurations.${sourceHost}.config.home-manager.users.vops;

      processSourceHost = sourceHost: let
        hmConfig = getSourceHM sourceHost;
        stacks = hmConfig.hmStacks or {};
        enabledWithDashboards =
          filterAttrs (
            _name: cfg:
              (cfg.enable or false) && (cfg ? openobserveDashboards) && (cfg.openobserveDashboards != [])
          )
          stacks;
      in
        mapAttrs (_name: cfg: cfg.openobserveDashboards) enabledWithDashboards;

      results = map processSourceHost sourceHosts;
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
      dbs = getBackupDatabases localHMConfig;
      hasPostgres = dbs.postgresContainers != [];
      hasSqlite = dbs.sqliteDatabases != [];
      hasDumps = hasPostgres || hasSqlite;

      dumpScript = pkgs.writeShellScript "borg-db-dump" ''
        set -euo pipefail
        mkdir -p "${dumpDir}"
        rm -f "${dumpDir}/${filePrefix}_"*
        TARGET_UID=$(${pkgs.coreutils}/bin/id -u ${user} 2>/dev/null || echo 1000)

        ${concatMapStringsSep "\n" (pg: ''
            if ${pkgs.util-linux}/bin/runuser -u ${user} -- env XDG_RUNTIME_DIR=/run/user/$TARGET_UID ${pkgs.podman}/bin/podman ps --format '{{.Names}}' 2>/dev/null | ${pkgs.gnugrep}/bin/grep -qw "${pg.name}"; then
              echo "Dumping PostgreSQL container: ${pg.name}..."
              ${pkgs.util-linux}/bin/runuser -u ${user} -- env XDG_RUNTIME_DIR=/run/user/$TARGET_UID ${pkgs.podman}/bin/podman exec "${pg.name}" pg_dumpall -U "${pg.user}" | ${pkgs.gzip}/bin/gzip -9 > "${dumpDir}/${filePrefix}_postgres_${pg.name}.sql.gz"
            fi
          '')
          dbs.postgresContainers}

        ${concatMapStringsSep "\n" (db: ''
            for f in ${db.path}; do
              if [ -f "$f" ]; then
                echo "Dumping SQLite database: $f..."
                ${pkgs.sqlite}/bin/sqlite3 -cmd ".timeout 10000" "$f" ".backup '${dumpDir}/${filePrefix}_sqlite_${db.name}_$(basename "$f")'"
              fi
            done
          '')
          dbs.sqliteDatabases}
      '';
    in {
      inherit hasDumps dumpDir filePrefix;
      paths = optional hasDumps dumpDir;
      readWritePaths = optional hasDumps dumpDir;
      preHook = optionalString hasDumps "${dumpScript}";
      postHook = optionalString hasDumps "rm -f '${dumpDir}/${filePrefix}_'*";
    };

    # Generates a generic ntfy notification script for batch jobs, systemd services, or hooks
    mkJobNotify = {
      pkgs,
      config,
      systemInfo,
      defaultService ? "Job",
      defaultTag ? "job",
      topic ? "alerts",
      extraResolveScript ? "",
    }:
      pkgs.writeShellScript "job-notify" ''
        JOB="''${1:-task}"
        STATUS="''${2:-0}"
        TAG="''${3:-${defaultTag}}"
        SERVICE="''${4:-${defaultService}}"
        TOPIC="''${5:-${topic}}"
        START="''${START_TIME:-}"
        DUR=""
        if [ -n "$START" ]; then
          DUR=" in $(( $(date +%s) - START ))s"
        fi

        TOKEN=$(cat "${config.sops.secrets."ntfy/ntfy_admin_token".path}" 2>/dev/null || true)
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
          ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
            "''${RESOLVE_FLAGS[@]}" \
            "''${AUTH_HEADER[@]}" \
            -H "Title: $SERVICE Success: $JOB on ${config.networking.hostName}" \
            -H "Tags: white_check_mark,$TAG" -H "Priority: default" \
            -d "$SERVICE job '$JOB' on ${config.networking.hostName} completed successfully$DUR." \
            "https://ntfy.${systemInfo.domain}/$TOPIC" || true
        else
          ${pkgs.curl}/bin/curl --connect-timeout 5 --max-time 10 --retry 2 -fsS \
            "''${RESOLVE_FLAGS[@]}" \
            "''${AUTH_HEADER[@]}" \
            -H "Title: $SERVICE Failure: $JOB on ${config.networking.hostName}" \
            -H "Tags: warning,$TAG" -H "Priority: high" \
            -d "$SERVICE job '$JOB' on ${config.networking.hostName} failed with exit code $STATUS after$DUR." \
            "https://ntfy.${systemInfo.domain}/$TOPIC" || true
        fi
      '';
  };

  # Import user configuration sets
  # userConfigs = import ./user-configs.nix lib pkgs;

  # Import user variables
  # userVars = import ./user-vars.nix lib pkgs;
}
