{ pkgs, home }:
let
  inherit (pkgs) lib;
  configPath = "${home.xdg.configHome}/oh-my-posh/claude.json";
  inherit (home.programs.claude-code.settings.statusLine) command;
in
assert lib.hasInfix configPath command;
(import ../lib/nushell.nix { inherit pkgs; }) {
  name = "claude-statusline";
  script = ./claude-statusline.nu;
  arguments = [
    (builtins.replaceStrings [ configPath ] [ "${home.xdg.configFile."oh-my-posh/claude.json".source}" ]
      command
    )
  ];
  inputs = [ pkgs.bash ];
}
