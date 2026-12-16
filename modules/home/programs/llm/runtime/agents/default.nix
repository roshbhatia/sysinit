{ pkgs, lib }:
let
  # Atuin owns the transcript store. Honor the selected Atuin installation
  # and supply the packaged binary when the caller has a minimal PATH.
  threadsPicker = pkgs.writeShellScriptBin "agents-threads" ''
    export PATH="$PATH:${
      lib.makeBinPath [
        pkgs.atuin
        pkgs.git
      ]
    }"
    exec ${pkgs.sysinit-gotools}/bin/agents-threads "$@"
  '';
in
pkgs.writeShellApplication {
  name = "agents";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.nodejs
    pkgs.openssh
    pkgs.task-board
    threadsPicker
  ];
  text = ''
    exec ${pkgs.nushell}/bin/nu --no-config-file ${./.}/launch.nu "$@"
  '';
}
