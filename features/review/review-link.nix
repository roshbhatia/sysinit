{ lib, pkgs }:
let
  source = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ./review-link.nu
      ./hook-event.nu
      ./timing.nu
      ./turn-history.nu
      ../git/review-checkpoint.nu
    ];
  };
  script = "${source}/review/review-link.nu";
in
pkgs.writeShellApplication {
  name = "agent-review-link";
  runtimeInputs = [
    pkgs.agent-diff
    pkgs.coreutils
    pkgs.git
    pkgs.leaf-pane
    pkgs.rex
  ];
  text = ''
    if [[ "''${1:-}" == --hook ]]; then
      exec ${pkgs.nushell}/bin/nu --no-config-file --stdin ${script} "$@"
    fi
    exec ${pkgs.nushell}/bin/nu --no-config-file ${script} "$@"
  '';
}
