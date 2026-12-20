{ inputs, pkgs, ... }:

{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.nixos-hardware.nixosModules.framework-desktop-amd-ai-max-300-series
    ./disko.nix
  ];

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
