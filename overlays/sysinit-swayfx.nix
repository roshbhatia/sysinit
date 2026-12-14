{
  inputs,
  ...
}:

_final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  # Remove when nixpkgs-unstable includes NixOS/nixpkgs@634ef3af2c.
  sway-unwrapped = prev.sway-unwrapped.overrideAttrs (
    old:
    let
      name = "handle-libinput-config-scroll-circular.patch";
      patches = old.patches or [ ];
    in
    {
      patches =
        patches
        ++
          prev.lib.optional
            (old.version == "1.12" && !(prev.lib.any (patch: (patch.name or "") == name) patches))
            (
              prev.fetchpatch2 {
                inherit name;
                url = "https://github.com/swaywm/sway/commit/1652c54b73f67df17b7b4ab0b0f7048204aa8104.patch?full_index=1";
                hash = "sha256-BZGG0e9vTwCNe1j5J0QUA7wKfqxSEz3w5OH8PgvIL+k=";
              }
            );
    }
  );

  sysinit-swayfx = prev.sway.override {
    sway-unwrapped = inputs.swayfx.packages.${prev.stdenv.hostPlatform.system}.default;
  };
}
