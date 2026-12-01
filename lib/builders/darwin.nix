{ lib, inputs }:

{
  buildDarwinSystem =
    {
      darwin,
      home-manager,
      stylix,
      onepassword-shell-plugins,
    }:
    {
      extraModules ? [ ],
      hostConfig,
      hostname,
      pkgs,
      profile,
      theme,
      values,
    }:
    darwin.lib.darwinSystem {
      inherit (hostConfig) system;
      specialArgs = {
        inherit
          inputs
          profile
          theme
          values
          ;
      };
      modules = [
        {
          _module.args = {
            inherit hostname;
          };
          nixpkgs.pkgs = lib.mkDefault pkgs;
          system.stateVersion = lib.mkDefault (hostConfig.stateVersion or 6);
        }
        inputs.determinate.darwinModules.default
        {
          nix.enable = false;
        }
        {
          config.sysinit.user.username = hostConfig.username;
        }
        (lib.optionalAttrs (values ? theme) {
          config.sysinit.theme = values.theme;
        })
        (lib.optionalAttrs (values ? darwin) {
          config.sysinit.darwin = values.darwin;
        })
        ../../modules/darwin
        ../../modules/darwin/home-manager.nix
        home-manager.darwinModules.home-manager
        stylix.darwinModules.stylix
        {
          home-manager.sharedModules = [
            onepassword-shell-plugins.hmModules.default
          ];
          documentation.enable = false;
        }
      ]
      ++ extraModules;
    };
}
