{
  home-manager.sharedModules = [
    (
      { lib, pkgs, ... }:
      let
        start = pkgs.writeScript "start-wayvnc" ''
          #!${lib.getExe pkgs.nushell} --no-config-file
          def main [config: path] {
              let address = (^${lib.getExe pkgs.tailscale} ip -4 | str trim)
              if ($address | is-empty) {
                  error make {msg: "Tailscale has no IPv4 address"}
              }
              exec ${lib.getExe pkgs.wayvnc} --config $config $address
          }
        '';
      in
      {
        systemd.user.services.wayvnc = {
          Unit = {
            Description = "Sway screen sharing over Tailscale";
            PartOf = [ "sway-session.target" ];
            ConditionPathExists = "%E/wayvnc/config";
          };
          Service = {
            ExecStart = "${start} %E/wayvnc/config";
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
