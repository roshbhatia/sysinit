{
  config,
  lib,
  pkgs,
  ...
}:
let
  k0s = import ../k0s.nix { inherit pkgs; };
  # Bulk media and downloads do not fit on the backup host.
  excludes = pkgs.writeText "homelab-backup-excludes" ''
    /storage/services/.zfs/snapshot/homelab-backup/.cull
    /storage/services/.zfs/snapshot/homelab-backup/.retired-*
    /storage/services/.zfs/snapshot/homelab-backup/audiobookshelf/.duplicate-audiobooks*
    /storage/services/.zfs/snapshot/homelab-backup/lidarr/config/MediaCover
    /storage/services/.zfs/snapshot/homelab-backup/lidarr/music
    /storage/services/.zfs/snapshot/homelab-backup/podgrab/assets
    /storage/services/.zfs/snapshot/homelab-backup/qbittorrent/downloads
    /storage/services/.zfs/snapshot/homelab-backup/slskd/data/downloads
    /storage/services/.zfs/snapshot/homelab-backup/slskd/data/incomplete
  '';
in
{
  systemd.services.homelab-backup = {
    description = "Back up homelab state to arrakis";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startAt = "*-*-* 03:30:00";
    path = [
      config.boot.zfs.package
      config.programs.ssh.package
      pkgs.coreutils
      pkgs.restic
      (pkgs.runCommand "k0s-bin" { } "mkdir -p $out/bin; ln -s ${k0s} $out/bin/k0s")
    ];
    environment = {
      RESTIC_REPOSITORY = "sftp:homelab-backup@arrakis.stork-eel.ts.net:restic";
      RESTIC_INSECURE_NO_PASSWORD = "true";
      RESTIC_CACHE_DIR = "/var/cache/homelab-backup";
    };
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "homelab-backup";
      CacheDirectory = "homelab-backup";
      CacheDirectoryMode = "0700";
      RuntimeDirectory = "homelab-backup";
      RuntimeDirectoryMode = "0700";
      Nice = 10;
      IOSchedulingClass = "idle";
      ExecStart = "${lib.getExe pkgs.nushell} --no-config-file ${./backup.nu} ${excludes}";
    };
  };
  systemd.timers.homelab-backup.timerConfig.Persistent = true;
  programs.ssh.extraConfig = ''
    Match localuser root user homelab-backup
      IdentityFile /root/.ssh/homelab-backup
      IdentitiesOnly yes
  '';
}
