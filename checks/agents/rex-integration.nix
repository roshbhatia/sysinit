{ pkgs, home }:
let
  inherit (pkgs) lib;
  rex = import ../../modules/home/programs/llm/lib/rex.nix { inherit lib; };
  manifest = pkgs.writeText "rex-integration.json" (
    builtins.toJSON {
      files =
        lib.genAttrs (map (root: "${root}/${rex.skill.name}/SKILL.md") rex.skill.roots) (
          path: home.home.file.${path}.source
        )
        // {
          ".claude/settings.json" = pkgs.sysinit.writeJSON "claude-settings.json" {
            inherit (home.programs.claude-code.settings) hooks;
          };
          ".codex/hooks.json" = home.home.file.".codex/hooks.json".source;
        };
    }
  );
in
(import ../lib/nushell.nix { inherit pkgs; }) {
  name = "rex-integration";
  script = ./rex-integration.nu;
  arguments = [
    manifest
    (lib.getExe' pkgs.rex "rex")
  ];
}
