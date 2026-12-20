{
  # Both drives sit behind a PCIe SATA card, so sdX names shift with the USB stick; use by-id.
  disko.devices.disk = {
    main = {
      type = "disk";
      device = "/dev/disk/by-id/ata-Samsung_SSD_860_EVO_1TB_S3Z8NB0JC02082K";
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
                "URTH-EFI"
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
                "urth-root"
              ];
              mountpoint = "/";
            };
          };
        };
      };
    };

    data = {
      type = "disk";
      device = "/dev/disk/by-id/ata-Samsung_SSD_850_EVO_500GB_S2RANB0J217877A";
      content = {
        type = "gpt";
        partitions.data = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            extraArgs = [
              "-L"
              "urth-data"
            ];
            mountpoint = "/data";
            mountOptions = [ "nofail" ];
          };
        };
      };
    };
  };
}
