{ pkgs, ... }:

{
  imports = [
    ../homelab-firewall.nix
    ../homelab/alerts.nix
    ../homelab/backup-client.nix
    ./controller.nix
    ./portal.nix
  ];

  services = {
    samba = {
      enable = true;
      settings = {
        global = {
          "server string" = "vorgossos";
          "map to guest" = "Never";
          "vfs objects" = "catia fruit streams_xattr";
          "fruit:encoding" = "native";
          "fruit:metadata" = "stream";
          "fruit:zero_file_id" = "yes";
          "fruit:nfs_aces" = "no";
        };
        storage = {
          path = "/storage";
          comment = "vorgossos ZFS storage";
          browseable = "yes";
          "guest ok" = "no";
          "valid users" = "rshnbhatia";
          "read only" = "no";
          "force user" = "rshnbhatia";
          "create mask" = "0644";
          "directory mask" = "0755";
        };
      };
    };

    zfs.autoScrub = {
      enable = true;
      interval = "monthly";
      pools = [ "storage" ];
    };

    nfs.server.enable = true;
  };

  # A directory on the OS disk can exist here while the USB enclosure is offline.
  systemd.services.samba-smbd = {
    after = [ "zfs-mount.service" ];
    unitConfig.ConditionPathIsMountPoint = "/storage/services";
    serviceConfig.ExecStartPre = "${pkgs.util-linux}/bin/findmnt --mountpoint /storage/services --source storage/services --types zfs";
  };

  networking.firewall = {
    interfaces = {
      "lxc+".allowedTCPPorts = [
        6443
        8132
        10250
      ];
      cilium_vxlan.allowedTCPPorts = [
        6443
        10250
      ];
      enp2s0 = {
        allowedTCPPorts = [
          139
          445
          2049
          4240
          6443
          8132
          10250
        ];
        allowedUDPPorts = [
          137
          138
          8472
        ];
      };
    };
  };
}
