{ lib, inputs }:
{
  mkHome =
    {
      home-manager,
      mkPkgs,
      mkOverlays,
    }:
    {
      system,
      username,
      hostname,
      profile ? "dev",
      theme ? false,
      stateVersion ? "26.05",
      values ? { },
    }:
    let
      pkgs = mkPkgs {
        inherit system;
        overlays = mkOverlays;
      };

      homeDirectory = if lib.hasSuffix "darwin" system then "/Users/${username}" else "/home/${username}";

      resolved = {
        inherit hostname;
        isDesktop = false;
        git = { };
        llm = { };
        theme = { };
        darwin = { };
        environment = { };
      }
      // values
      // {
        user = (values.user or { }) // {
          inherit username;
        };
      };
    in
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;

      extraSpecialArgs = {
        inherit inputs profile theme;
        values = resolved;
      };

      modules = [
        ../../features/theme/options.nix
        ../../modules/home/programs/llm/options.nix
        ../../features/git/options.nix
        ../../modules/home
        {
          home = {
            inherit username homeDirectory stateVersion;
          };

          sysinit = {
            inherit (resolved)
              git
              llm
              theme
              ;
          };
        }
      ];
    };
}
