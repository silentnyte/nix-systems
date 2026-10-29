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
  };

  base = {
    paths =
      [
        "${systemInfo.persistStorageDir}/home/vops/stacks/config"
        "${systemInfo.persistStateDir}/home/vops/stacks/data"
        "${systemInfo.persistBackupDir}/repos"
      ]
      ++ dbHooks.paths;
    encryption = {
      mode = "repokey-blake2";
      passCommand = "cat ${config.sops.secrets."borg-nixos-pveVM/passphrase".path}";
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
        startAt = "03:00";
        postHook = ''
          ${notify} local $exitStatus
          ${dbHooks.postHook}
        '';
      };
  };

  # Central BorgBackup repository hosting
  services.borgbackup.repos = {
    m1s = {
      path = "${systemInfo.persistBackupDir}/repos/m1s";
      user = "borg";
      group = "borg";
      authorizedKeysAppendOnly = lib.optional (systemsConfig.m1s.borgPublicKey != "") systemsConfig.m1s.borgPublicKey;
      quota = "50G";
    };
    vps = {
      path = "${systemInfo.persistBackupDir}/repos/vps";
      user = "borg";
      group = "borg";
      authorizedKeysAppendOnly = lib.optional (systemsConfig.vps.borgPublicKey != "") systemsConfig.vps.borgPublicKey;
      quota = "30G";
    };
  };
}
