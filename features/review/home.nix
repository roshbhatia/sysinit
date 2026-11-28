{ pkgs, ... }:
{
  home.packages = [
    pkgs.agent-diff
    pkgs.leaf-pane
    pkgs.agent-review-link
    (pkgs.callPackage ../wezterm/context-hook.nix { })
  ];
}
