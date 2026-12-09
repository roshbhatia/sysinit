{
  config,
  lib,
  pkgs,
  values,
  profile ? "workstation",
  theme ? true,
  inputs ? { },
  ...
}:

{
  environment.etc."brave/policies/managed/sysinit.json" = lib.mkIf values.isDesktop {
    text = builtins.toJSON (
      import ../../features/brave/policies.nix {
        inherit lib;
        config = config.home-manager.users.${values.user.username};
      }
    );
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupCommand = "${pkgs.trash-cli}/bin/trash-put";
    extraSpecialArgs = {
      inherit
        values
        inputs
        profile
        theme
        ;
    };

    users.${values.user.username} =
      {
        ...
      }:
      {
        imports = [
          ../../features/theme/options.nix
          ../home/programs/llm/options.nix
          ../../features/git/options.nix

          ../home
        ]
        ++ lib.optionals values.isDesktop [
          ./home/desktop.nix
          ../../features/launcher/nixos.nix
          ./home/streaming.nix
          ../../features/brave/home.nix
          ../../features/obsidian/home.nix
        ];

        home.homeDirectory = "/home/${values.user.username}";

        sysinit = {
          git = values.git or { };
          llm = values.llm or { };
          theme = values.theme or { };
        };
      };
  };
}
