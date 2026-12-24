# Arariel hardware — KVM VPS (1 vCPU Xeon E5-2699 v4, 2G RAM, virtio disk
# vda, BIOS boot — no EFI). Recon 2026-12-20 via the provider's Debian 12.
_: {
  flake.nixosModules.ararielHardware =
    { modulesPath, ... }:
    {
      imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

      nixpkgs.hostPlatform = "x86_64-linux";

      boot = {
        initrd.availableKernelModules = [
          "virtio_pci"
          "virtio_blk"
          "virtio_scsi"
          "virtio_net"
          "sd_mod"
        ];
        kernelModules = [ "kvm-intel" ];
        loader.grub = {
          enable = true;
          # device comes from disko's EF02 partition (mirroredBoots) —
          # setting it here too trips the duplicated-devices assertion.
        };
      };
    };
}
