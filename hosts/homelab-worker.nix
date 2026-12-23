{
  hostname,
  lib,
  pkgs,
  ...
}:
let
  controller = "vorgossos.local";
  interface =
    {
      arrakis = "enp10s0";
      urth = "enp191s0";
    }
    .${hostname};
  k0s = pkgs.fetchurl {
    url = "https://github.com/k0sproject/k0s/releases/download/v1.36.6+k0s.0/k0s-v1.36.6+k0s.0-amd64";
    hash = "sha256-JuraJyzzWkZxYTM90yu/KxY79iDEOfk7V1G81glwDKA=";
    executable = true;
  };
in
{
  imports = [ ./homelab-firewall.nix ];

  boot = {
    supportedFilesystems = [ "nfs" ];
    kernelModules = [
      "br_netfilter"
      "overlay"
    ];
    kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.ipv4.conf.all.accept_local" = 1;
      "fs.inotify.max_user_instances" = 8192;
      "fs.inotify.max_user_watches" = 524288;
    };
  };
  networking.firewall = {
    interfaces."lxc+".allowedTCPPorts = [ 10250 ];
    interfaces.${interface} = {
      allowedTCPPorts = [
        4240
        10250
      ];
      allowedUDPPorts = [ 8472 ];
    };
  };
  # Existing homelab hostPath volumes use this directory on every eligible node.
  fileSystems."/storage/services" = {
    device = "${controller}:/storage/services";
    fsType = "nfs4";
    options = [
      "vers=4.2"
      "hard"
      "_netdev"
      "nofail"
      "x-systemd.after=avahi-daemon.service"
    ];
  };
  systemd.services.k0sworker = {
    description = "Homelab Kubernetes worker";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    unitConfig = {
      ConditionPathExists = "/var/lib/k0s-join/worker-token";
      RequiresMountsFor = "/storage/services";
    };
    path = [
      pkgs.util-linux
      pkgs.iproute2
      pkgs.iptables
      pkgs.kmod
      pkgs.nfs-utils
      pkgs.coreutils
    ];
    serviceConfig = {
      Delegate = true;
      KillMode = "process";
      TasksMax = "infinity";
      LimitNOFILE = 999999;
      ExecStartPre = "${lib.getExe' pkgs.util-linux "findmnt"} --mountpoint /storage/services --types nfs4 --source ${controller}:/storage/services";
      ExecStart = "${k0s} worker --taints=homelab.local/compute=true:NoSchedule --token-file=/var/lib/k0s-join/worker-token";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };
}
