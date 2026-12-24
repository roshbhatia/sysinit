{
  config,
  hostname,
  lib,
  pkgs,
  ...
}:
let
  port = 2586;
  hosts = [
    "arrakis"
    "urth"
    "vorgossos"
  ];
  address = name: "${name}.stork-eel.ts.net";
  # Each host watches the next one, so a host that is down is reported once.
  peer = {
    arrakis = "urth";
    urth = "vorgossos";
    vorgossos = "arrakis";
  };
  nu = "${lib.getExe pkgs.nushell} --no-config-file";
  notify = pkgs.writeShellScriptBin "homelab-notify" ''
    export HOMELAB_NTFY_SERVERS="${
      lib.concatMapStringsSep " " (name: "http://${address name}:${toString port}") hosts
    }"
    exec ${nu} ${./notify.nu} "$@"
  '';
in
{
  environment.systemPackages = [ notify ];
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];
  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = "http://${address hostname}:${toString port}";
      listen-http = ":${toString port}";
    };
  };
  systemd = {
    services.homelab-health = {
      description = "Homelab health alerts";
      after = [
        "network-online.target"
        "tailscaled.service"
      ];
      wants = [ "network-online.target" ];
      path = [
        notify
        pkgs.coreutils
        pkgs.iputils
        pkgs.smartmontools
        pkgs.util-linux
      ]
      ++ lib.optionals (hostname == "vorgossos") [
        config.boot.zfs.package
        (pkgs.runCommand "k0s-bin" { }
          "mkdir -p $out/bin; ln -s ${import ../k0s.nix { inherit pkgs; }} $out/bin/k0s"
        )
      ];
      environment = {
        HOMELAB_PEER = address peer.${hostname};
      }
      // lib.optionalAttrs (hostname == "vorgossos") {
        HOMELAB_BACKUP_STAMP = "/var/lib/homelab-backup/last-success";
      };
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "homelab-health";
        ExecStart = "${nu} ${./health.nu}";
        TimeoutStartSec = 120;
      };
    };
    timers.homelab-health = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = "5min";
      };
    };
  };
}
