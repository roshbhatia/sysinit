{
  lib,
  nushell,
  pr-review,
  rex,
  writeShellApplication,
}:
writeShellApplication {
  name = "pr-review-pane";
  runtimeInputs = [
    pr-review
    rex
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./pr-review-pane.nu} "$@"
  '';
}
