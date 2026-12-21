{ inputs, pkgs, ... }:

{
  imports = [ inputs.nixos-hardware.nixosModules.framework-desktop-amd-ai-max-300-series ];

  # Both drives sit behind a PCIe SATA card, so sdX names shift; use labels.
  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/urth-root";
      fsType = "ext4";
    };
    "/boot" = {
      device = "/dev/disk/by-label/URTH-EFI";
      fsType = "vfat";
      options = [ "umask=0077" ];
    };
    "/data" = {
      device = "/dev/disk/by-label/urth-data";
      fsType = "ext4";
      options = [ "nofail" ];
    };
  };

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;
    initrd.availableKernelModules = [
      "nvme"
      "ahci"
      "xhci_pci"
      "usb_storage"
      "usbhid"
      "sd_mod"
    ];
    kernelModules = [ "kvm-amd" ];
    # Let the iGPU map 22 GiB of the 32 GiB unified memory (4 KiB pages); the default caps GTT near 15 GiB.
    kernelParams = [
      "ttm.pages_limit=5767168"
      "ttm.page_pool_size=5767168"
    ];
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
  };

  hardware = {
    enableRedistributableFirmware = true;
    graphics.enable = true;
  };

  services.fwupd.enable = true;
}
