{ lib, pkgs, ... }:
let
  rex = import ./lib/rex.nix { inherit lib; };
  registry = import ./harnesses/registry.nix;
  roots = lib.unique (map (h: h.skillRoot) (builtins.attrValues registry) ++ rex.skill.roots);
  skillFile = pkgs.writeText "rex-SKILL.md" rex.skill.text;
in
{
  sysinit.llm.instructions.additionalSkillDescriptions.${rex.skill.name} = rex.skill.description;

  home.file = lib.listToAttrs (
    map (root: lib.nameValuePair "${root}/${rex.skill.name}/SKILL.md" { source = skillFile; }) roots
  );
}
