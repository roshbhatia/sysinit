final: _prev:
let
  sources = final.nvfetcherSources;
  platform = final.stdenv.hostPlatform;
  releases = {
    aarch64-darwin = sources.leaf;
    x86_64-darwin = sources.leaf-x86_64-darwin;
    aarch64-linux = sources.leaf-aarch64-linux;
    x86_64-linux = sources.leaf-x86_64-linux;
  };
in
{
  leaf-reader = final.stdenvNoCC.mkDerivation {
    pname = "leaf-reader";
    inherit (releases.${platform.system}) version src;
    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    nativeBuildInputs = final.lib.optionals platform.isLinux [ final.autoPatchelfHook ];
    buildInputs = final.lib.optionals platform.isLinux [
      final.alsa-lib
      final.stdenv.cc.cc.lib
    ];

    installPhase = ''
      runHook preInstall
      install -Dm755 leaf "$out/bin/leaf"
      install -Dm644 LICENSE "$out/share/licenses/leaf-reader/LICENSE"
      install -Dm644 README.md "$out/share/doc/leaf-reader/README.md"
      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      test "$("$out/bin/leaf" version)" = "leaf $version"
      runHook postInstallCheck
    '';

    # `leaf rex install` writes this file into the Rex config directory, which
    # Home Manager owns, so it is generated here and loaded from the store.
    passthru.rexPlugin = final.runCommand "leaf-rex-plugin-${final.leaf-reader.version}" { } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME/.config/rex"
      touch "$HOME/.config/rex/init.lua"
      # The installer asks Rex to reload its config; the build has no server.
      export LEAF_REX=${final.coreutils}/bin/true
      ${final.lib.getExe final.leaf-reader} rex install
      install -Dm644 "$HOME/.config/rex/plugins/leaf/init.lua" "$out/init.lua"
    '';

    meta = with final.lib; {
      description = "Terminal reader for PDFs, Markdown, web articles, and diffs";
      homepage = "https://github.com/roshbhatia/leaf";
      license = licenses.mit;
      mainProgram = "leaf";
      platforms = builtins.attrNames releases;
      sourceProvenance = [ sourceTypes.binaryNativeCode ];
    };
  };
}
