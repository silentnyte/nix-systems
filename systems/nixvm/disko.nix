# disko.nix
# Disk layout for Proxmox VE Guest VM (Dual virtual SCSI disks)
# - scsi0 (/dev/sda): OS root & bootloader (main)
# - scsi1 (/dev/sdb): Dedicated persistent state (data)
# - VirtioFS: Bulk storage (/persist/storage) configured in configuration.nix
{systemInfo, ...}: {
  disko.devices = {
    disk = {
      # ── OS / System Disk (Proxmox SCSI 0) ──────────────────────────────────
      main = {
        device = "/dev/sda";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            BOOT = {
              size = "512M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                extraArgs = ["-n" "BOOT" "-F" "32"];
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
            nixos-root = {
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                extraArgs = ["-L" "nixos-root"];
                mountpoint = "/";
                mountOptions = ["noatime" "errors=remount-ro"];
              };
            };
          };
        };
      };

      # ── Dedicated State Disk (Proxmox SCSI 1) ──────────────────────────────
      data = {
        device = "/dev/sdb";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            nixos-state = {
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                extraArgs = ["-L" "nixos-state"];
                mountpoint = systemInfo.persistStateDir;
                mountOptions = ["noatime" "data=ordered"];
              };
            };
          };
        };
      };
    };
  };
  fileSystems."${systemInfo.persistStateDir}".neededForBoot = true;
}
