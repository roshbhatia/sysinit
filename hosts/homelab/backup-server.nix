{ pkgs, ... }:
{
  users.groups.homelab-backup = { };
  users.users.homelab-backup = {
    isSystemUser = true;
    group = "homelab-backup";
    home = "/var/lib/homelab-backup";
    createHome = true;
    homeMode = "0700";
    shell = pkgs.bashInteractive;
    openssh.authorizedKeys.keys = [
      ''restrict,command="internal-sftp" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBp3gMcY5SpKnIHLp67kQybgs5Jz8k+m/iOoua9Lqz9n homelab-backup@vorgossos''
    ];
  };
}
