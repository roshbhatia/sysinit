{
  lib,
  nushell,
  pr-review,
  sysinit-ty,
  writeShellApplication,
}:
writeShellApplication {
  name = "pr-review-pane";
  runtimeInputs = [
    pr-review
    sysinit-ty
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./pr-review-pane.nu} "$@"
  '';
}
