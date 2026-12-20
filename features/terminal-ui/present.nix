{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  rex,
  terminal-ui,
}:
writeShellApplication {
  name = "terminal-ui-present";
  runtimeInputs = [
    coreutils
    rex
    terminal-ui
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./present.nu} "$@"
  '';
}
