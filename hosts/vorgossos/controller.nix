{ pkgs, lib, ... }:
let
  k0s = import ../k0s.nix { inherit pkgs; };
  network = "homelab-network.service";
  site = "/etc/homelab/network.env";
in
{
  users.groups.vorgossos-storage.gid = 1000;
  users.users.rshnbhatia.extraGroups = [ "vorgossos-storage" ];
  boot.kernelModules = [
    "br_netfilter"
    "overlay"
  ];
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv4.conf.all.accept_local" = 1;
    "net.ipv4.conf.all.rp_filter" = 0;
    "fs.inotify.max_user_instances" = 8192;
    "fs.inotify.max_user_watches" = 524288;
  };
  environment.etc = {
    "sysctl.d/99-cilium-interfaces.conf".text = ''
      -net.ipv4.conf.lxc*.rp_filter = 0
      -net.ipv4.conf.cilium_*.rp_filter = 0
    '';
    "k0s/containerd.d/kubevirt-devices.toml".text = ''
      version = 3
      [plugins."io.containerd.cri.v1.runtime"]
        device_ownership_from_security_context = true
    '';
    "exports.d/homelab-services.exports".source = "/run/homelab/homelab-services.exports";
    "k0s/k0s.yaml".source = "/run/homelab/k0s.yaml";
    "k0s/kubelet-resolv.conf".source = "/run/homelab/kubelet-resolv.conf";
  };
  environment.systemPackages = [
    (pkgs.runCommand "homelab-k0s" { } "mkdir -p $out/bin; ln -s ${k0s} $out/bin/k0s")
  ];
  # Retain the snapshot policy for recovery. Automatic pruning was inactive at cutover.
  services.sanoid = {
    enable = true;
    datasets.storage = {
      recursive = true;
      frequently = 0;
      hourly = 0;
      daily = 7;
      weekly = 2;
      monthly = 1;
      yearly = 0;
      autosnap = true;
      autoprune = true;
    };
  };
  systemd = {
    timers.sanoid.wantedBy = lib.mkForce [ ];
    services = {
      homelab-network = {
        description = "Render controller and NFS settings from the private site inventory";
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          EnvironmentFile = site;
          RuntimeDirectory = "homelab";
          ExecStart = "${pkgs.nushell}/bin/nu --no-config-file ${./render-network.nu} ${./k0s.yaml}";
        };
      };
      nfs-server = {
        requires = [ network ];
        after = [
          network
          "avahi-daemon.service"
        ];
      };
      k0scontroller = {
        description = "Homelab Kubernetes controller and worker";
        wantedBy = [ "multi-user.target" ];
        requires = [ network ];
        wants = [ "network-online.target" ];
        after = [
          network
          "zfs-mount.service"
          "network-online.target"
        ];
        unitConfig = {
          ConditionPathIsMountPoint = "/storage/services";
          ConditionPathExists = [
            "/etc/k0s/secret-encryption.yaml"
            "|/var/lib/k0s/pki/ca.crt"
            "|/etc/k0s/initialize-empty"
          ];
        };
        path = with pkgs; [
          util-linux
          iproute2
          iptables
          kmod
          nfs-utils
          coreutils
        ];
        serviceConfig = {
          Delegate = true;
          KillMode = "process";
          LimitNOFILE = 999999;
          LimitCORE = "infinity";
          TasksMax = "infinity";
          Restart = "always";
          RestartSec = 10;
          ExecStartPre = "${pkgs.util-linux}/bin/findmnt --mountpoint /storage/services --source storage/services --types zfs";
          ExecStart = ''${k0s} controller --config=/etc/k0s/k0s.yaml --enable-worker --no-taints "--kubelet-extra-args=--max-pods=128 --resolv-conf=/etc/k0s/kubelet-resolv.conf"'';
        };
      };
      mdns-router-alias = {
        wantedBy = [ "multi-user.target" ];
        requires = [ "avahi-daemon.service" ];
        after = [ "avahi-daemon.service" ];
        partOf = [ "avahi-daemon.service" ];
        serviceConfig = {
          EnvironmentFile = site;
          ExecStart = "${pkgs.avahi}/bin/avahi-publish -a -R router.local \${ROUTER}";
          Restart = "on-failure";
        };
      };
      mdns-aliases = {
        wantedBy = [ "multi-user.target" ];
        wants = [ "avahi-daemon.service" ];
        after = [
          "k0scontroller.service"
          "avahi-daemon.service"
        ];
        path = with pkgs; [
          kubectl
          avahi
          gnused
          util-linux
          coreutils
        ];
        environment.KUBECONFIG = "/var/lib/k0s/pki/admin.conf";
        serviceConfig = {
          EnvironmentFile = site;
          ExecStart = "${pkgs.bash}/bin/bash ${./mdns-aliases.sh}";
          Restart = "always";
          RestartSec = 30;
        };
      };
    };
  };
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="152d", ATTR{idProduct}=="0578", TEST=="power/control", ATTR{power/control}="on"
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="05e3", ATTR{idProduct}=="0625|0626", TEST=="power/control", ATTR{power/control}="on"
    ACTION=="add|change", KERNEL=="sd[a-z]", SUBSYSTEMS=="usb", ATTRS{idVendor}=="152d", ATTRS{idProduct}=="0578", ATTR{device/timeout}="120"
  '';
}
