{
  # Only the system disk. The installer formats every disk named here, so the
  # drives of the `storage` pool must stay out of this file.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/ata-RS512GSSD310_EC120601A014482";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            extraArgs = [
              "-n"
              "VORG-EFI"
            ];
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            extraArgs = [
              "-L"
              "vorgossos-root"
            ];
            mountpoint = "/";
          };
        };
      };
    };
  };
}
