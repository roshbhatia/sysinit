final: prev:
let
  revision = "999d94648540700e0549699046b490808a0eb1de";
  version = "4.27.0-roshbhatia-2026-12-08";
in
{
  sysinit-gh-dash = prev.gh-dash.overrideAttrs (old: {
    inherit version;
    src = final.fetchFromGitHub {
      owner = "roshbhatia";
      repo = "gh-dash";
      rev = revision;
      hash = "sha256-sPnoR9rgp3/RpDJej2rFA3ZFmggBNH0iSnjLJGplot0=";
    };
    vendorHash = "sha256-edFzZpM1DIwFnMLQlOuh5c8CFzYm3X2YheGFDgOLZ0I=";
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
