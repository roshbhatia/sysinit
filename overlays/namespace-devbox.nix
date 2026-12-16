final: _prev:
let
  version = "0.0.216";
  releases = {
    aarch64-darwin = [
      "darwin_arm64"
      "e2160c65e071994f892fa6b7790da8ad57112559911a06c69c5503a2f3c2619b"
    ];
    x86_64-darwin = [
      "darwin_amd64"
      "698498d68adcad03ae26a45a94b8c5d0e76a84289e1f6efed638e8ad7bc468d4"
    ];
    aarch64-linux = [
      "linux_arm64"
      "4735dcfc27c98da8db7c57a28e2b52eab7355c4d9fbf8f308a55fc0db893536f"
    ];
    x86_64-linux = [
      "linux_amd64"
      "c34d23f406dd6f8d5deb90b765196186d49f5ef00606b5a07f7d5bfe8f322704"
    ];
  };
  release = releases.${final.stdenv.hostPlatform.system};
in
{
  namespace-devbox = final.stdenvNoCC.mkDerivation {
    pname = "namespace-devbox";
    inherit version;
    src = final.fetchurl {
      url = "https://get.namespace.so/packages/devbox/v${version}/devbox_${version}_${builtins.head release}.tar.gz";
      sha256 = builtins.elemAt release 1;
    };
    sourceRoot = ".";
    dontStrip = true;
    installPhase = ''
      install -Dm755 devbox "$out/bin/devbox"
    '';
    doInstallCheck = final.stdenv.buildPlatform.canExecute final.stdenv.hostPlatform;
    installCheckPhase = ''
      "$out/bin/devbox" session connect --help | grep -F -- '--session'
    '';
    meta = {
      description = "Namespace Devbox CLI";
      homepage = "https://namespace.so/devbox";
      mainProgram = "devbox";
      platforms = builtins.attrNames releases;
    };
  };
}
