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
      ]
      ++ dbHooks.paths;
    # Re-downloadable ONNX models
    exclude = [
      "**/immich/model-cache"
    ];
    encryption = {
      mode = "repokey-blake2";
      passCommand = "cat ${config.sops.secrets."borg-m1s/passphrase".path}";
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
    "d ${systemInfo.persistBackupDir}/dumps 0750 vops users -"
  ];

  services.borgbackup.jobs = {
    local =
      base
      // {
        repo = "${systemInfo.persistBackupDir}/borg-${config.networking.hostName}";
        startAt = "01:00";
        postHook = ''
          ${notify} local $exitStatus
          ${dbHooks.postHook}
        '';
      };
    remote = let
      remoteHost = systemsConfig.nixvm.hostIP;
      # Pin nixvm's SSH host key to prevent TOFU MITM on remote Borg backups
      knownHostsFile = pkgs.writeText "borg-known-hosts" "${remoteHost} ${systemsConfig.nixvm.sshPublicKey}\n";
    in
      base
      // {
        repo = "borg@${remoteHost}:.";
        environment = {
          BORG_RSH = "ssh -i ${config.sops.secrets."borg-m1s/id_ed25519".path} -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${knownHostsFile} -o GlobalKnownHostsFile=/dev/null -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=4";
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
