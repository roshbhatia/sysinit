# Build fixes the pinned nixpkgs lacks. Remove an entry once nixpkgs has it.
_final: prev:
let
  inherit (prev) lib;
in
{
  # NixOS/nixpkgs#607718: clang 23 rejects the pointer type. krunkit, which
  # Colima needs, links this library.
  gfxstream =
    if
      prev.stdenv.hostPlatform.isDarwin && !(lib.hasInfix "MacNative.m" (prev.gfxstream.postPatch or ""))
    then
      prev.gfxstream.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace host/gl/glestranslator/EGL/MacNative.m \
            --replace-fail 'IOSurfaceRef* surface = (IOSurfaceRef*)iosurface;' 'IOSurfaceRef surface = (IOSurfaceRef)iosurface;'
        '';
      })
    else
      prev.gfxstream;

  # The Python project is named specify-cli, so the metadata check finds no
  # spec-kit distribution.
  spec-kit = prev.spec-kit.overrideAttrs { dontCheckPythonMetadata = true; };
}
