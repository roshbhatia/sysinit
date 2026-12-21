{ pkgs, ... }:

{
  fonts.packages = [
    pkgs.cm-web-fonts
    pkgs.ibm-plex
    pkgs.source-serif
    pkgs.nerd-fonts.symbols-only
    pkgs.wumpusMono
    pkgs.ioskeleyMono
  ];
}
