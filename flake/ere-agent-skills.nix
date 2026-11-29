{
  pkgs,
  lib ? pkgs.lib,
}:
let
  skills = import ../modules/home/programs/llm/skills/render.nix { inherit pkgs; };
  # Ere runner selection and terminal control belong to the controller.
  guestSkills = builtins.removeAttrs skills.allSkills [ "ere-runner" ];
  files =
    lib.mapAttrs' (name: path: lib.nameValuePair "${name}/SKILL.md" path) guestSkills
    // lib.filterAttrs (name: _: !(lib.hasPrefix "ere-runner/" name)) skills.skillExtraFiles;
  catalog = pkgs.linkFarm "ere-agent-skill-links" files;
in
pkgs.runCommand "ere-agent-skills" { } ''
  cp -aL ${catalog} "$out"
''
