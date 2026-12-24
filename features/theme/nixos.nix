{
  lib,
  pkgs,
  values,
  ...
}:

{
  imports = [
    ./options.nix
    ./stylix.nix
  ]
  ++ lib.optional values.isDesktop ./fonts.nix;

  stylix.targets = lib.mkIf (!values.isDesktop) {
    qt.enable = false;
    font-packages.enable = false;
  };

  stylix.image = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
}
