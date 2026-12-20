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
    pkgs.rex
  ];
  text = ''
    exec ${pkgs.nushell}/bin/nu --no-config-file ${source}/review/open.nu "$@"
  '';
}
