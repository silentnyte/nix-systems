# disko.nix
# Disk layout for Cloud VPS (Single-disk Btrfs with BIOS-compat partition)
{systemInfo, ...}: {
  disko.devices = {
    disk = {
      main = {
        device = "/dev/vda";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            biosCompat = {
              size = "1M";
              type = "EF02";
              priority = 1;
            };
            BOOT = {
              size = "512M";
              priority = 2;
              content = {
                type = "filesystem";
                format = "vfat";
                extraArgs = ["-n" "BOOT" "-F" "32"];
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
            nixos-data = {
              size = "100%";
              priority = 3;
              content = {
                type = "btrfs";
                extraArgs = ["-f" "-L" "nixos-data"];
                subvolumes = {
                  "@root" = {
                    mountpoint = "/";
                    mountOptions = ["compress=zstd:1" "noatime"];
                  };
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
