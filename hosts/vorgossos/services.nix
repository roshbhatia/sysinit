{ pkgs, ... }:

{
  imports = [ ../homelab-firewall.nix ];

  services.samba = {
    enable = true;
    settings = {
      global = {
        "server string" = "vorgossos";
        "map to guest" = "Bad User";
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
        "guest ok" = "yes";
        "read only" = "no";
        "force user" = "rshnbhatia";
        "create mask" = "0644";
        "directory mask" = "0755";
      };
    };
  };

  # A directory on the OS disk can exist here while the USB enclosure is offline.
  systemd.services.samba-smbd = {
    after = [ "zfs-mount.service" ];
    unitConfig.ConditionPathIsMountPoint = "/storage/services";
    serviceConfig.ExecStartPre = "${pkgs.util-linux}/bin/findmnt --mountpoint /storage/services --source storage/services --types zfs";
  };

  # The homelab inventory provisions the client ACL in /etc/exports.d.
  services.nfs.server.enable = true;
  networking.firewall = {
    interfaces = {
      "lxc+".allowedTCPPorts = [
        6443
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
