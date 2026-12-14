final: prev:
let
  revision = "22f4ed56d5d512a8674fdfdbb7750f8a9430ad20";
  version = "4.27.0-roshbhatia-2026-12-14";
in
{
  sysinit-gh-dash = prev.gh-dash.overrideAttrs (old: {
    inherit version;
    src = final.fetchFromGitHub {
      owner = "roshbhatia";
      repo = "gh-dash";
      rev = revision;
      hash = "sha256-3uuatW4AAIAp6jNyl8vt9uIulDVtC6oiIVQ5DHLjsp0=";
    };
    vendorHash = "sha256-KtX46koRoAJxhCRWO93BYW3CirpV4BJFATM03CAB83Y=";
    ldflags = [
      "-s"
      "-w"
      "-X github.com/dlvhdr/gh-dash/v4/cmd.Version=${version}"
      "-X github.com/dlvhdr/gh-dash/v4/cmd.Commit=${revision}"
    ];
    meta = old.meta // {
      homepage = "https://github.com/roshbhatia/gh-dash";
      changelog = "https://github.com/roshbhatia/gh-dash/commit/${revision}";
    };
  });
}
