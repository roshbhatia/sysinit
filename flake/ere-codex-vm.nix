{ pkgs }:
let
  catalog = import ./ere-agent-skills.nix { inherit pkgs; };
  guest = import "${pkgs.path}/nixos/lib/eval-config.nix" {
    inherit pkgs;
    system = null;
    modules = [
      "${pkgs.path}/nixos/modules/virtualisation/kubevirt.nix"
      {
        networking.hostName = "ere-codex";
        networking.useDHCP = true;
        system.stateVersion = "26.05";

        users.users.ere = {
          isNormalUser = true;
          createHome = true;
        };
        security.sudo.extraRules = [
          {
            users = [ "ere" ];
            commands = [
              {
                command = "ALL";
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];
        services.openssh.settings = {
          PasswordAuthentication = false;
          PermitRootLogin = "no";
        };
        services.cloud-init.settings.datasource_list = [ "NoCloud" ];

        systemd.tmpfiles.rules = [
          "d /root/.agents 0700 root root -"
          "C /root/.agents/skills - root root - ${catalog}"
        ];
        environment.systemPackages = with pkgs; [
          bubblewrap
          codex
          curl
          git
          jq
          nushell
          ripgrep
          websocat
        ];
      }
    ];
  };
in
guest.config.system.build.kubevirtImage
