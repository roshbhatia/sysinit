{
  pkgs,
  config,
  lib,
  ...
}:
let
  bravePolicyDirectory = "/Library/Managed Preferences";
  bravePolicyPath = "${bravePolicyDirectory}/com.brave.Browser.plist";
  bravePolicies = import ../../features/brave/policies.nix {
    inherit lib;
    config = config.home-manager.users.${config.sysinit.user.username};
  };
  bravePolicyFile = (pkgs.formats.plist { }).generate "brave-policies.plist" bravePolicies;
in
{
  imports = [
    ../shared/options/user.nix
    ../shared/codex-hooks.nix
    ./options.nix
    ../../features/git/options.nix

    ./rift.nix
    ./clamshell.nix
    ./borders.nix
    ./codesign.nix
    ./defaults-incremental.nix
    ./desktop.nix
    ./homebrew.nix
    ./keybindings.nix
    ./log-retention.nix
    ./macos-tools.nix
    ./ollama.nix
    ../../features/ssh/darwin.nix
    ../../features/system-upgrade/darwin.nix
    ./security.nix
    ./sketchybar.nix
    ../../features/theme/darwin.nix
    ./system.nix
    ../../features/tailscale/service.nix
  ];

  # Managed preferences require a plist on disk. `defaults write` does not create it.
  system.activationScripts.postActivation.text = ''
    if ! /usr/bin/cmp -s ${bravePolicyFile} ${lib.escapeShellArg bravePolicyPath}; then
      /bin/mkdir -p ${lib.escapeShellArg bravePolicyDirectory}
      /usr/bin/install -m 0644 -o root -g wheel ${bravePolicyFile} ${lib.escapeShellArg bravePolicyPath}
      /usr/bin/killall -u ${lib.escapeShellArg config.system.primaryUser} cfprefsd || true
    fi
  '';

  system.build.applications = pkgs.buildEnv {
    name = "system-applications";
    paths = config.environment.systemPackages;
    pathsToLink = [ "/Applications" ];
  };
}
