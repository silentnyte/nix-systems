# disko.nix
# Disk layout for Baremetal PC (Single-disk NVMe Btrfs with subvolumes)
{systemInfo, ...}: {
  disko.devices = {
    disk = {
      main = {
        device = "/dev/nvme0n1";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            BOOT = {
              size = "1G";
              type = "EF00";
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
