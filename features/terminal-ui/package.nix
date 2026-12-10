{
  buildNpmPackage,
  lib,
  makeWrapper,
  nodejs_24,
  stdenv,
  xdg-utils,
}:
buildNpmPackage {
  pname = "sysinit-terminal-ui";
  version = "0.1.0";
  nodejs = nodejs_24;
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./package.json
      ./package-lock.json
      ./view.mjs
      ./view.test.mjs
    ];
  };
  npmDepsHash = "sha256-Z54GagvkU1WPQ2A7zIUPv1s8WEwml0aX4GdkX0Ajn78=";
  dontNpmBuild = true;
  npmFlags = [ "--ignore-scripts" ];
  nativeBuildInputs = [ makeWrapper ];

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    node --test view.test.mjs
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/terminal-ui"
    cp -r node_modules view.mjs "$out/lib/terminal-ui/"
    makeWrapper ${lib.getExe nodejs_24} "$out/bin/terminal-ui" \
      --set SYSINIT_TERMINAL_UI_OPEN ${
        if stdenv.hostPlatform.isDarwin then "/usr/bin/open" else "${xdg-utils}/bin/xdg-open"
      } \
      --add-flags "$out/lib/terminal-ui/view.mjs"
    runHook postInstall
  '';

  meta.mainProgram = "terminal-ui";
}
