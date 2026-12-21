{ lib, pkgs }:
let
  source = lib.fileset.toSource {
    root = ../.;
    fileset = ./.;
  };
in
pkgs.writeShellApplication {
  name = "agent-diff";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.flock
    pkgs.git
    # The readiness probe talks to the review editor with `nvim --remote-expr`;
    # a Rex action starts this command without the user's PATH.
    pkgs.neovim-unwrapped
    pkgs.rex
  ];
  text = ''
    exec ${pkgs.nushell}/bin/nu --no-config-file ${source}/review/open.nu "$@"
  '';
}
