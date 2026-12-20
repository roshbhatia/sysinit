{ pkgs, homeManagerLib }:
{
  editor-workbench = import ./editor-workbench.nix { inherit pkgs; };

  diff-pane = import ./diff-pane.nix { inherit pkgs; };

  editor-composition = import ./editor-composition.nix { inherit pkgs homeManagerLib; };

  editor-config = import ./editor-config.nix { inherit pkgs; };
}
