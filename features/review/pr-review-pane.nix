{
  lib,
  nushell,
  pr-review,
  sysinit-ty,
  terminal-ui,
  wezterm,
  writeShellApplication,
  stdenv,
  xdg-utils,
}:
let
  launch = writeShellApplication {
    name = "pr-review-open-diff";
    text = ''
      exec ${lib.getExe sysinit-ty} pane spawn "$WEZTERM_PANE" --direction right --percent 60 -- "$@"
    '';
  };
in
writeShellApplication {
  name = "pr-review-pane";
  runtimeInputs = [
    pr-review
    sysinit-ty
    terminal-ui
    wezterm
  ];
  text = ''
    export SYSINIT_PR_REVIEW_LAUNCHER=${lib.getExe launch}
    export SYSINIT_PR_REVIEW_OPEN=${
      if stdenv.hostPlatform.isDarwin then "/usr/bin/open" else "${xdg-utils}/bin/xdg-open"
    }
    export SYSINIT_PR_REVIEW_PANE="$0"
    exec ${lib.getExe nushell} --no-config-file ${./pr-review-pane.nu} "$@"
  '';
}
