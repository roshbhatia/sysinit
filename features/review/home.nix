{ pkgs, ... }:
{
  home.packages = [
    pkgs.agent-diff
    pkgs.leaf-pane
    pkgs.agent-review-link
    pkgs.pr-review
    pkgs.pr-review-pane
    (pkgs.callPackage ../wezterm/context-hook.nix { })
  ];
}
