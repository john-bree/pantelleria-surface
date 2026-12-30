# Jehoel disk layout: btrfs root (the persistent subvolume) + /nix, swap.
{ inputs, ... }:
{
  flake.nixosModules.jehoelDisko = {
    imports = [ inputs.disko.nixosModules.disko ];

    disko.devices = {
      disk = {
        main = {
          type = "disk";
          device = "/dev/nvme0n1"; # adjust during provisioning
          content = {
            type = "gpt";
            partitions = {
              esp = {
                size = "1G";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                };
              };
              btrfs = {
                size = "100%";
                content = {
                  type = "btrfs";
                  extraArgs = [ "-f" ];
                  subvolumes = {
                    # Subvolume name is historical (preservation era); it is the root.
                    persistent = {
                      mountpoint = "/";
                      mountOptions = [
                        "compress=zstd"
                        "noatime"
                      ];
                    };
                    nix = {
                      mountpoint = "/nix";
                      mountOptions = [
                        "compress=zstd"
                        "noatime"
                      ];
                    };
                    swap = {
                      mountpoint = "/swap";
                      mountOptions = [ "noatime" ];
                    };
                  };
                };
              };
            };
          };
        };
      };

    };

    fileSystems = {
      "/nix".neededForBoot = true;
    };

    # Swapfile on the /swap btrfs subvolume
    swapDevices = [
      {
        device = "/swap/swapfile";
        size = 32 * 1024;
      }
    ];
  };
}
