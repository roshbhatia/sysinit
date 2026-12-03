_final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  nh =
    if prev.nh ? cargoDeps then
      prev.nh.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./patches/nh-darwin-profile-target.patch ];
      })
    else
      prev.nh.override {
        nh-unwrapped = prev.nh-unwrapped.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ./patches/nh-darwin-output-path.patch ];
        });
      };
}
