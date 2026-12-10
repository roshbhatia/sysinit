{
  lib,
  nushell,
  pr-review,
  sysinit-ty,
  wezterm,
  writeShellApplication,
}:
writeShellApplication {
  name = "pr-review-pane";
  runtimeInputs = [
    pr-review
    sysinit-ty
    wezterm
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./pr-review-pane.nu} "$@"
  '';
}
