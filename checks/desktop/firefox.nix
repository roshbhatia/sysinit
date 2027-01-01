{
  pkgs,
  darwinConfigurations,
  nixosConfigurations,
}:
let
  configs = builtins.filter (config: config.programs.firefox.enable) (
    map (host: host.home-manager.users.${host.sysinit.user.username}) [
      darwinConfigurations.lv426.config
      nixosConfigurations.arrakis.config
    ]
  );
  # The policies name one extension file per host platform. The check reads only
  # the text, and its builder cannot build the other platform's file.
  fixtures = pkgs.writeText "firefox-rendered.json" (
    builtins.unsafeDiscardStringContext (
      builtins.toJSON (
        map (config: {
          chrome = config.programs.firefox.profiles.default.userChrome;
          content = config.programs.firefox.profiles.default.userContent;
          tridactyl = config.xdg.configFile."tridactyl/themes/stylix.css".text;
          newtab = config.home.file.".local/share/firefox/newtab.html".text;
          background = config.lib.stylix.colors.base00;
          policies = config.programs.firefox.policies;
        }) configs
      )
    )
  );
in
pkgs.runCommand "firefox-theme-and-bindings-test"
  {
    nativeBuildInputs = [ pkgs.nushell ];
  }
  ''
    nu --no-config-file ${./firefox.nu} ${fixtures} ${../../features/firefox/tridactylrc}
    touch "$out"
  ''
