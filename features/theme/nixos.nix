{ pkgs, ... }:

{
  imports = [
    ./options.nix
    ./fonts.nix
    ./stylix.nix
  ];

  stylix.image = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
}
