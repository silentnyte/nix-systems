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
    # Re-downloadable ONNX models and OpenVINO JIT cache
    exclude = [
      "**/immich/model-cache"
    ];
    encryption = {
      mode = "repokey-blake2";
      passCommand = "cat ${config.sops.secrets."borg-nixvm/passphrase".path}";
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
  systemd.tmpfiles.rules = [
    "d ${systemInfo.persistBackupDir} 0755 root root -"
    "d ${systemInfo.persistBackupDir}/dumps 0700 root root -"
    "d ${systemInfo.persistBackupDir}/repos 0750 borg borg -"
  ];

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

  # Reclaim space in append-only remote repos (remote prune appends checkpoints without freeing segments)
  systemd.services.borg-compact-repos = {
    description = "Compact remote append-only BorgBackup repositories";
    serviceConfig = {
      Type = "oneshot";
      User = "borg";
      Group = "borg";
      ExecStart = [
        "${pkgs.borgbackup}/bin/borg compact ${lib.escapeShellArg "${systemInfo.persistBackupDir}/repos/m1s"}"
        "${pkgs.borgbackup}/bin/borg compact ${lib.escapeShellArg "${systemInfo.persistBackupDir}/repos/vps"}"
      ];
    };
  };

  systemd.timers.borg-compact-repos = {
    description = "Weekly compaction of remote append-only BorgBackup repositories";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "Sun *-*-* 04:00:00";
      Persistent = true;
    };
  };
}
