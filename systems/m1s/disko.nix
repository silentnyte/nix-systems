# disko.nix
# Disk layout for HardKernel ODROID-M1S (Dual-disk: eMMC + NVMe)
# Compatible with nixos-anywhere and nix-odroid-m1s
{systemInfo, ...}: {
  disko.devices = {
    disk = {
      # ── eMMC (/dev/mmcblk0) ────────────────────────────────────────────────
      # Sector 0-33: GPT partition table
      # Sector 64 (32 KiB): Raw Rockchip U-Boot binary (u-boot-rockchip.bin)
      # 16 MiB+: BOOT (FAT32) & nixos-root (Btrfs / @root)
      main = {
        device = "/dev/mmcblk0";
        type = "disk";
        postCreateHook = ''
          for p in /etc/u-boot-rockchip.bin /tmp/u-boot-rockchip.bin; do
            if [ -f "$p" ]; then
              echo "Writing Rockchip U-Boot binary from $p to /dev/mmcblk0 (sector 64)..."
              dd if="$p" of=/dev/mmcblk0 bs=512 seek=64 conv=notrunc,fsync
              break
            fi
          done
        '';
        content = {
          type = "gpt";
          partitions = {
            BOOT = {
              priority = 1;
              start = "16M";
              size = "512M";
              content = {
                type = "filesystem";
                format = "vfat";
                extraArgs = ["-n" "BOOT" "-F" "32"];
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
            nixos-root = {
              priority = 2;
              size = "100%";
              content = {
                type = "btrfs";
                extraArgs = ["-f" "-L" "nixos-root"];
                subvolumes = {
                  "@root" = {
                    mountpoint = "/";
                    mountOptions = ["compress=zstd:1" "noatime"];
                  };
                };
              };
            };
          };
        };
      };

      # ── NVMe (/dev/nvme0n1) ────────────────────────────────────────────────
      # High-throughput data subvolumes: /nix, /persist/state, /persist/storage
      data = {
        device = "/dev/nvme0n1";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            nixos-data = {
              size = "100%";
              content = {
                type = "btrfs";
                extraArgs = ["-f" "-L" "nixos-data"];
                subvolumes = {
                  "@nix" = {
                    mountpoint = "/nix";
                    mountOptions = ["compress=zstd:1" "noatime"];
                  };
                  "@state" = {
                    mountpoint = systemInfo.persistStateDir;
                    mountOptions = ["compress=zstd:1" "noatime"];
                  };
                  "@storage" = {
                    mountpoint = systemInfo.persistStorageDir;
                    mountOptions = ["compress=zstd:1" "noatime"];
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  fileSystems."/nix".neededForBoot = true;
  fileSystems."${systemInfo.persistStateDir}".neededForBoot = true;
  fileSystems."${systemInfo.persistStorageDir}".neededForBoot = true;
}
