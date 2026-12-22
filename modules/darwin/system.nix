{
  config,
  lib,
  pkgs,
  hostname,
  ...
}:

let
  commandPath = import ../shared/command-path.nix { inherit lib; };
  systemPath = commandPath.systemEntriesFor true;
  user = config.sysinit.user.username;
  launchdUserPath = lib.concatStringsSep ":" (
    commandPath.homeEntriesFor true "/etc/profiles/per-user/${user}/bin" config.users.users.${user}.home
  );
  systemGenerationPruner = pkgs.sysinit.writeShellScript "sysinit-prune-system-generations" (
    builtins.readFile ../../features/system-upgrade/prune-system-generations.sh
  );
in
{

  nix.enable = false;

  determinateNix.customSettings = {
    experimental-features = "nix-command flakes";
    extra-substituters = "https://roshbhatia.cachix.org https://nix-community.cachix.org https://numtide.cachix.org https://devenv.cachix.org";
    extra-trusted-public-keys = "roshbhatia.cachix.org-1:K7Kq2esJYhrV/aCH8Xl7h54y8NULg/k+7WkObNT9VDk= nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs= numtide.cachix.org-1:2ps1kLBUWjxIneOy1Ik6cQjb41X0iXVXeHigGmycPPE= devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=";
    trusted-users = [
      "root"
      config.sysinit.user.username
    ];
    fallback = true;
    max-jobs = 2;
    cores = 6;
    connect-timeout = 10;
    auto-optimise-store = true;

    narinfo-cache-negative-ttl = 60;

    lazy-trees = false;
  };

  # Determinate Nixd collects whenever it chooses, in runs that delete
  # thousands of files during the working day. Collect at night instead.
  determinateNix.determinateNixd.garbageCollector.strategy = "disabled";

  launchd.daemons.nix-gc.serviceConfig = {
    ProgramArguments = [ "/nix/var/nix/profiles/default/bin/nix-collect-garbage" ];
    ProcessType = "Background";
    LowPriorityIO = true;
    StartCalendarInterval = [
      {
        Hour = 3;
        Minute = 0;
      }
    ];
    StandardOutPath = "/var/log/nix-gc.log";
    StandardErrorPath = "/var/log/nix-gc.log";
  };

  launchd.daemons.system-generation-prune.serviceConfig = {
    ProgramArguments = [
      "${systemGenerationPruner}"
      "/nix/var/nix/profiles/system"
      "/run/current-system"
      "/nix/var/nix/profiles/default/bin/nix-env"
      "/usr/bin/readlink"
      "/bin/sleep"
      "60"
      "1"
    ];
    ProcessType = "Background";
    # Watching the system symlinks pins old closures through UserEventAgent.
    RunAtLoad = true;
    StartInterval = 300;
  };

  networking.hostName = lib.mkDefault hostname;

  users.users.${config.sysinit.user.username}.home = "/Users/${config.sysinit.user.username}";

  environment = {
    variables.TERMINFO_DIRS = lib.mkForce [
      "${pkgs.ncurses}/share/terminfo"
      "/usr/share/terminfo"
    ];
    shells = [
      pkgs.bashInteractive
      pkgs.nushell
      pkgs.zsh
    ];

    pathsToLink = [
      "/share/bash-completion"
      "/share/fish"
      "/share/nushell"
    ];

    variables.PATH = lib.mkForce (lib.concatStringsSep ":" systemPath);
  };

  documentation.enable = false;

  system = {
    tools."darwin-uninstaller".enable = false;
    activationScripts = {
      launchd.text = lib.mkBefore ''
        sysinit_launchd_uid="$(/usr/bin/id -u -- ${lib.escapeShellArg user})"
        if /bin/launchctl print "gui/$sysinit_launchd_uid" >/dev/null 2>&1; then
          /bin/launchctl asuser "$sysinit_launchd_uid" \
            /usr/bin/sudo --user=${lib.escapeShellArg user} -- \
            /bin/launchctl setenv PATH ${lib.escapeShellArg launchdUserPath}
        fi
      '';
      postActivation.text = ''
        /usr/bin/pmset -a disablesleep 0
        /usr/bin/pmset -b displaysleep 5 sleep 10
        /bin/rm -f /var/db/sysinit/closed-lid-ssh-enabled
        if ! /usr/bin/cmp -s /etc/nix/nix.custom.conf /var/db/sysinit/nix-settings.applied; then
          /bin/launchctl kickstart -k system/systems.determinate.nix-daemon
          /nix/var/nix/profiles/default/bin/nix store info --store daemon >/dev/null
          /usr/bin/install -d -m 755 /var/db/sysinit
          /usr/bin/install -m 600 /etc/nix/nix.custom.conf /var/db/sysinit/nix-settings.applied
        fi
      '';
    };

    defaults.LaunchServices.LSQuarantine = false;
    primaryUser = config.sysinit.user.username;
  };
}
