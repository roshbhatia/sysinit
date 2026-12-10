{
  chromium,
  coreutils,
  gh,
  git,
  github-projections,
  graphviz,
  hunk,
  imagemagick,
  leaf-reader,
  xdg-utils,
  lib,
  nushell,
  stdenv,
  terminal-ui,
  timg,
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
    imagemagick
    terminal-ui
    timg
  ]
  ++ lib.optionals stdenv.hostPlatform.isDarwin [ leaf-reader ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    chromium
    xdg-utils
  ];
  text = ''
    export SYSINIT_PR_REVIEW_CLI="$0"
    exec ${lib.getExe nushell} --no-config-file ${source}/review/pr-review.nu "$@"
  '';
}
