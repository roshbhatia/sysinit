{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  rex,
  leaf-reader,
}:
writeShellApplication {
  name = "leaf-pane";
  runtimeInputs = [
    coreutils
    rex
    leaf-reader
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./leaf-pane.nu} "$@"
  '';
}
