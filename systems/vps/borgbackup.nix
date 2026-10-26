{
  config,
  lib,
  pkgs,
  systemInfo,
  systemsConfig,
  ...
}: let
  dbHooks = lib.myLib.mkDatabaseDumpHooks {
    inherit pkgs;
    dumpDir = "${systemInfo.persistBackupDir}/dumps";
    localHMConfig = config.home-manager.users.vops;
  };

  notify = lib.myLib.mkJobNotify {
    inherit pkgs config systemInfo;
    defaultService = "BorgBackup";
    defaultTag = "backup";
    extraResolveScript = ''
      M1S_IP=$(${pkgs.glibc.getent}/bin/getent hosts "${lib.toLower systemsConfig.m1s.hostName}.ts.${systemInfo.domain}" | ${pkgs.gawk}/bin/awk '{print $1}' || true)
      M1S_IP="''${M1S_IP:-${systemsConfig.m1s.tsIP}}"
      RESOLVE_ARG=(--resolve "ntfy.${systemInfo.domain}:443:$M1S_IP")
    '';
  };

  base = {
    paths =
      [
        "${systemInfo.persistStorageDir}/home/vops/stacks/config"
        "${systemInfo.persistStateDir}/home/vops/stacks/data"
      ]
      ++ dbHooks.paths;
    encryption = {
      mode = "repokey-blake2";
      passCommand = "cat ${config.sops.secrets."borg-vps/passphrase".path}";
    };
    compression = "auto,zstd";
    dateFormat = "+%Y-%m-%dT%H:%M:%S";
    extraArgs = "-v --show-rc";
    failOnWarnings = false;
    prune.keep = {
      within = "1d";
      daily = 7;
      weekly = 4;
      monthly = 3;
    };
    preHook = ''
      export START_TIME=$(${pkgs.coreutils}/bin/date +%s)
      ${dbHooks.preHook}
    '';
    inherit (dbHooks) readWritePaths;
  };
in {
  warnings = lib.optional (
    (config.home-manager.users.vops.hmModules.hmDbBackup.enable or false)
    && (config.services.borgbackup.jobs != {})
    && dbHooks.hasDumps
  ) "Host '${config.networking.hostName}': Both hmDbBackup and services.borgbackup.jobs are enabled with active database dumps. Both will write dumps to '${systemInfo.persistBackupDir}/dumps' (using 'hm_' and 'borg_' prefixes). Consider keeping only one enabled to avoid duplicate dump overhead.";

  services.borgbackup.jobs = {
    local =
      base
      // {
        repo = "${systemInfo.persistBackupDir}/borg-${config.networking.hostName}";
        startAt = "01:00";
        extraInitArgs = ["--storage-quota=8G"];
        prune.keep = {
          within = "1d";
          daily = 2;
        };
        postHook = ''
          ${notify} local $exitStatus
          ${dbHooks.postHook}
        '';
      };
    remote =
      base
      // {
        repo = "borg@${lib.toLower systemsConfig.nixos-pveVM.hostName}.ts.${systemInfo.domain}:.";
        environment = {
          BORG_RSH = "ssh -i ${config.sops.secrets."borg-vps/id_ed25519".path} -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=4";
          # BORG_RELOCATED_REPO_ACCESS_IS_OK = "yes";
        };
        startAt = "02:00";
        postHook = ''
          ${notify} remote $exitStatus
          ${dbHooks.postHook}
        '';
      };
  };
}
