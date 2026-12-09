final: _prev:
let
  inherit (final) lib stdenv;
  sources = {
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha512-mRve/mC5Y1HORgX9TmyZB0nrfG5dlWQwRnmauxt4Ovpr7AcGg+wRPDLX8tCKLYu22tVI270r8XkSn/l6aUEVsA==";
    };
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha512-qhbjVTLoEmpHS5K77HuFbQVDJrMuPLjmALlLg16l146KjtHMN6j9GK5nyTKfLSRJm0SaU3VCTxyy1FOZYrkMjw==";
    };
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha512-aCZZlH84fUpW7izZjtstIeflk+QgnI3jxSjwHzjSgxPZoJ62yrDiKLEwwSvONG6Cy1+sY1UXPtKlp/TZr590ng==";
    };
  };
  source = sources.${stdenv.hostPlatform.system};
in
{
  opencode-browse = stdenv.mkDerivation (finalAttrs: {
    pname = "opencode-browse";
    version = "0.4.0";

    src = final.fetchurl {
      url = "https://registry.npmjs.org/@opencode/browse-${source.target}/-/browse-${source.target}-${finalAttrs.version}.tgz";
      inherit (source) hash;
    };

    nativeBuildInputs = [
      final.makeWrapper
    ]
    ++ lib.optional stdenv.hostPlatform.isLinux final.autoPatchelfHook;
    buildInputs = lib.optional stdenv.hostPlatform.isLinux stdenv.cc.cc.lib;
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 bin/browse "$out/bin/browse"
      wrapProgram "$out/bin/browse" --set OPENCODE_BROWSER_AUTO_UPDATE off
      runHook postInstall
    '';

    meta = {
      description = "Browser automation for agents with Firefox and Chromium support";
      homepage = "https://github.com/anomalyco/browse";
      license = lib.licenses.mit;
      mainProgram = "browse";
      platforms = builtins.attrNames sources;
    };
  });
}
