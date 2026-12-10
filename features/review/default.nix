{
  flake.modules.homeManager.review = ./home.nix;
  perSystem =
    { pkgs, ... }:
    {
      packages = {
        inherit (pkgs)
          agent-diff
          agent-review-link
          github-projections
          leaf-pane
          pr-review
          pr-review-pane
          ;
      };
    };
}
