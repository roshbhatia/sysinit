{ personal }:

{
  system = "aarch64-darwin";
  platform = "darwin";
  profile = "workstation";
  stateVersion = 6;
  homeStateVersion = "26.05";
  extraModules = [
    ../../features/system-upgrade/public-remote.nix
    ./builders.nix
    {
      services.comin.enable = true;
      homebrew.enable = true;
      homebrew.onActivation.cleanup = "uninstall";

      # Grouped by purpose, with a small spacer between groups.
      system.defaults.dock.persistent-apps =
        let
          spacer = {
            spacer.small = true;
          };
        in
        [
          # Terminal and browsers
          "/Applications/Rex.app"
          "/Applications/Firefox.app"
          spacer
          # Personal
          "/Applications/Vesktop.app"
          "/Applications/fMess.app"
          "/System/Applications/Messages.app"
          "/System/Applications/Music.app"
          "/Applications/VLC.app"
          spacer
          # Access and system
          "/Applications/1Password.app"
          "/Applications/Hammerspoon.app"
          "/System/Applications/Utilities/Activity Monitor.app"
          "/System/Applications/System Settings.app"
        ];
    }
  ];
  inherit (personal) username;
  values = {
    inherit (personal) git homelab;
    packages = [
      "beads"
      "black"
      "claude-powerline"
      "fluxcd"
      "markdownlint-cli"
      "mcp-proxy"
      "mermaid-cli"
      "spec-kit"
      "stack"
      "temporal-cli"
    ];
    environment.PUPPETEER_EXECUTABLE_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
    rex = {
      hosts = personal.rexHosts;
      tailnet = personal.rexTailnet;
    };
    theme.base16Scheme = personal.rosePine;
    darwin.homebrew.additionalPackages.casks = [
      "google-chrome"
      "vesktop"
      "vlc"
    ];
    darwin.openssh = {
      enable = true;
      inherit (personal) authorizedKeys;
    };
  };
}
