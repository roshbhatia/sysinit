{
  home-manager.sharedModules = [
    (
      { lib, pkgs, ... }:
      {
        systemd.user.services.wayvnc = {
          Unit = {
            Description = "Sway screen sharing over Tailscale";
            PartOf = [ "sway-session.target" ];
            ConditionPathExists = "%E/wayvnc/config";
          };
          Service = {
            ExecStart = lib.concatStringsSep " " [
              (lib.getExe pkgs.nushell)
              "--no-config-file"
              "${./start-wayvnc.nu}"
              (lib.getExe pkgs.tailscale)
              (lib.getExe pkgs.wayvnc)
              "%E/wayvnc/config"
            ];
            Restart = "on-failure";
            RestartSec = "5s";
          };
          Install.WantedBy = [ "sway-session.target" ];
        };
      }
    )
  ];
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 5900 ];
}
