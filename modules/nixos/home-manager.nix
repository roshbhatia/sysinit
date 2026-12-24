{
  lib,
  pkgs,
  values,
  profile ? "workstation",
  theme ? true,
  inputs ? { },
  ...
}:

{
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
          ../../features/firefox/home.nix
          ../../features/obsidian/home.nix
        ];

        stylix.targets = lib.mkIf (!values.isDesktop) {
          qt.enable = false;
          font-packages.enable = false;
        };

        home.homeDirectory = "/home/${values.user.username}";

        sysinit = {
          git = values.git or { };
          llm = values.llm or { };
          theme = values.theme or { };
        };
      };
  };
}
