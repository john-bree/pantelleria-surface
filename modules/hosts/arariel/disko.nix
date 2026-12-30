# Arariel disk — single 30G virtio disk, BIOS boot: GPT with a 1M EF02
# BIOS-boot partition (GRUB core image) + ext4 root. No swap partition;
# zram covers the 2G RAM. Wipes the provider's Debian install.
{ inputs, ... }:
{
  flake.nixosModules.ararielDisko = {
    imports = [ inputs.disko.nixosModules.disko ];

    disko.devices.disk.main = {
      type = "disk";
      device = "/dev/vda";
      content = {
        type = "gpt";
        partitions = {
          boot = {
            size = "1M";
            type = "EF02";
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };
  };
}
