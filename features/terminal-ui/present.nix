{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  sysinit-ty,
  terminal-ui,
}:
writeShellApplication {
  name = "terminal-ui-present";
  runtimeInputs = [
    coreutils
    sysinit-ty
    terminal-ui
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./present.nu} "$@"
  '';
}
