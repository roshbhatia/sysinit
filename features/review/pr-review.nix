{
  chromium,
  coreutils,
  gh,
  git,
  github-projections,
  graphviz,
  hunk,
  lib,
  nushell,
  stdenv,
  terminal-ui,
  xdg-utils,
  writeShellApplication,
}:
let
  source = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../github/gh-pr-state.nu
      ./pr-breakdown.nu
      ./pr-projection.nu
      ./pr-visual.nu
      ./pr-review.nu
    ];
  };
in
writeShellApplication {
  name = "pr-review";
  passthru.src = "${source}/review/pr-review.nu";
  runtimeInputs = [
    coreutils
    gh
    git
    github-projections
    graphviz
    hunk
    terminal-ui
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ chromium ];
  text = ''
    export SYSINIT_PR_REVIEW_OPEN=${
      if stdenv.hostPlatform.isDarwin then "/usr/bin/open" else "${xdg-utils}/bin/xdg-open"
    }
    export SYSINIT_PR_REVIEW_CLI="$0"
    exec ${lib.getExe nushell} --no-config-file ${source}/review/pr-review.nu "$@"
  '';
}
