{
  lib,
  pkgs,
  hostname,
  ...
}:
let
  # Hosts that take this repository's x86_64-linux jobs for pushes to main.
  hosts = [
    "arrakis"
    "urth"
  ];
in
{
  config = lib.mkIf (lib.elem hostname hosts) {
    services.github-runners.sysinit = {
      enable = true;
      name = "${hostname}-sysinit";
      url = "https://github.com/roshbhatia/sysinit";
      tokenFile = "/var/lib/secrets/github-runner-sysinit";
      replace = true;
      extraLabels = [
        hostname
        "nix"
        "tailscale"
      ];
      extraPackages = with pkgs; [
        cachix
        curl
        jq
        openssh
        tailscale
      ];
      extraEnvironment.ACTIONS_RUNNER_HOOK_JOB_STARTED = pkgs.sysinit.writeShellScript "sysinit-runner-job-guard.sh" (
        builtins.readFile ./github-runner-guard.sh
      );
    };
    systemd.services.github-runner-sysinit = {
      after = [ "tailscaled.service" ];
      wants = [ "tailscaled.service" ];
    };
  };
}
