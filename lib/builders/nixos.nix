{ lib, inputs }:

{
  buildNixosSystem =
    {
      home-manager,
      stylix,
      nix-gaming ? null,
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
    lib.nixosSystem {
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
          system.stateVersion = lib.mkDefault (hostConfig.stateVersion or "26.05");
        }
        {
          config.sysinit.user.username = hostConfig.username;
        }
        (lib.optionalAttrs (values ? theme) {
          config.sysinit.theme = values.theme;
        })
        (lib.optionalAttrs (values ? git) {
          config.sysinit.git = values.git;
        })
        home-manager.nixosModules.home-manager
        stylix.nixosModules.stylix
        ../../modules/nixos
        ../../modules/nixos/home-manager.nix
        {
          documentation.enable = false;
        }
      ]
      ++ lib.optionals (hostConfig ? hardware) [ hostConfig.hardware ]
      ++ lib.optionals ((hostConfig.desktop or false) && nix-gaming != null) [
        nix-gaming.nixosModules.pipewireLowLatency
        nix-gaming.nixosModules.platformOptimizations
      ]
      ++ extraModules;
    };
}
