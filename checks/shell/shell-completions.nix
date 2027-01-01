{ pkgs }:
let
  completions =
    builtins.head
      (import ../../features/completions/home.nix { inherit pkgs; }).home.packages;
in
(import ../lib/native.nix { inherit pkgs; }) {
  name = "shell-completions-test";
  inputs = [
    pkgs.bashInteractive
    pkgs.zsh
    pkgs.fish
  ];
  environment.COMPLETION_ROOT = completions;
  commands = [
    [
      "bash"
      "-c"
      ''

        source "$COMPLETION_ROOT/share/bash-completion/completions/ere.bash"
        complete -p ere

      ''
    ]
    [
      "zsh"
      "-c"
      ''

        fpath=("$COMPLETION_ROOT/share/zsh/site-functions" $fpath)
        autoload -Uz compinit
        compinit -d "$HOME/.zcompdump"
        [[ $_comps[ere] == _ere && $_comps[sgg] == _sgg ]]

      ''
    ]
    [
      "fish"
      "-c"
      ''

        source "$COMPLETION_ROOT/share/fish/vendor_completions.d/ere.fish"
        complete --command ere | string length -q

      ''
    ]
    [
      "nu"
      "--no-config-file"
      "${./shell-completions.nu}"
      "${completions}"
    ]
  ];
}
