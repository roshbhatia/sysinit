{
  fetchurl,
  lib,
  stdenvNoCC,
}:
let
  version = "0.4.0";
  sources = {
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-jt8zW08Am0JWHJ3VG9kdgSbR5r/mZvtGgLcNv72XW4Q=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-ffeQJJrQKkhIIW2vjceso6+yuGU6aQBU+Ylr9Ii3thg=";
    };
    x86_64-linux = {
      platform = "linux-amd64";
      hash = "sha256-Mo1wNhvxM2f3fLNkgHbRJE1tYKWp8Vv2teN20xJHkns=";
    };
  };
  source = sources.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation {
  pname = "github-projections";
  inherit version;
  src = fetchurl {
    url = "https://github.com/githubnext/projections/releases/download/v${version}/gh-projections-${source.platform}";
    inherit (source) hash;
  };
  dontUnpack = true;
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/projections"
    runHook postInstall
  '';
  meta = {
    description = "Compare structured views of code changes";
    homepage = "https://githubnext.com/projects/projections/";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "projections";
  };
}
