{ inputs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    inputs.disko.nixosModules.disko
    ./disko.nix
    ./services.nix
  ];

  boot = {
    initrd.availableKernelModules = [
      "ahci"
      "xhci_pci"
      "usb_storage"
      "uas"
      "usbhid"
      "sd_mod"
    ];
    kernelModules = [ "kvm-amd" ];
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;

    # The `storage` pool predates this entry and lives on three USB drives.
    # It is imported as it is; disko.nix does not name its disks.
    supportedFilesystems.zfs = true;
    zfs = {
      extraPools = [ "storage" ];
      devNodes = "/dev/disk/by-id";
    };
  };

  # ZFS refuses to import a pool without a host id; this one is the id the
  # pool was last imported with.
  networking.hostId = "7f14dd83";

  hardware = {
    enableRedistributableFirmware = true;
    graphics.enable = true;
  };
}
