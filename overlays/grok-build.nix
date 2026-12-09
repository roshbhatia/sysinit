final: _prev:
let
  sources = final.nvfetcherSources;
  platforms = {
    aarch64-darwin = sources.grok-build;
    x86_64-darwin = sources.grok-build-x86_64-darwin;
    aarch64-linux = sources.grok-build-aarch64-linux;
    x86_64-linux = sources.grok-build-x86_64-linux;
  };
  source = platforms.${final.stdenv.hostPlatform.system};
in
{
  grok-build = final.stdenvNoCC.mkDerivation {
    pname = "grok-build";
    inherit (source) version src;
    nativeBuildInputs = [ final.makeWrapper ];
    dontUnpack = true;
    # The release executable contains the agent host runtime.
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 "$src" "$out/libexec/grok"
      makeWrapper "$out/libexec/grok" "$out/bin/grok" --set GROK_DISABLE_AUTOUPDATER 1
      runHook postInstall
    '';
    meta = {
      description = "Unified Grok Build terminal agent";
      homepage = "https://docs.grok.com/build/whats-new";
      license = final.lib.licenses.unfree;
      mainProgram = "grok";
      platforms = builtins.attrNames platforms;
    };
  };
}
