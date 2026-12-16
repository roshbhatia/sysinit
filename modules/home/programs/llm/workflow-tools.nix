{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  skills = {
    scaffold-author = inputs.scaffold + "/skills/scaffold-author/SKILL.md";
    scaffold-operate = inputs.scaffold + "/skills/scaffold-operate/SKILL.md";
    orc-operate = inputs.orc + "/skills/orc-operate/SKILL.md";
  };
  frontmatter = import ./lib/frontmatter.nix { inherit lib; };
  roots = lib.unique (map (h: h.skillRoot) (builtins.attrValues (import ./harnesses/registry.nix)));
  registry = pkgs.callPackage (inputs.orc + "/extras") {
    changesPackage = null;
    tracesPackage = null;
  };
  providers = { inherit (registry) local harness zmx; };
in
{
  sysinit.llm.instructions = {
    additionalSkillDescriptions = lib.mapAttrs (
      name: path: (frontmatter.parse name (builtins.readFile path)).attrs.description
    ) skills;
    skillRoutes = [
      {
        intent = "Write a workflow whose completed steps must survive interruption";
        skills = [ "scaffold-author" ];
      }
      {
        intent = "Start, inspect, retry or replay a durable workflow";
        skills = [ "scaffold-operate" ];
      }
      {
        intent = "Coordinate authorized agent assignments, collect child reports, or inspect a human review gate";
        skills = [ "orc-operate" ];
      }
    ];
  };
  # Home Manager joins per-provider directories with symlinks; Orc discovers manifest files.
  xdg.configFile = lib.mapAttrs' (
    name: provider:
    lib.nameValuePair "orc/providers/${name}.yaml" {
      source = "${provider}/share/orc/providers/${name}/provider.yaml";
    }
  ) providers;
  home = {
    file = lib.mergeAttrsList (
      map (
        root:
        lib.mapAttrs' (name: path: lib.nameValuePair "${root}/${name}/SKILL.md" { source = path; }) skills
      ) roots
    );
    packages = [
      inputs.scaffold.packages.${system}.default
      inputs.orc.packages.${system}.default
      (pkgs.callPackage (inputs.scaffold + "/extras/agents-session") { })
    ]
    ++ builtins.attrValues providers;
    sessionVariables.ORC_AGENT_REGISTRY = "${config.xdg.configHome}/sysinit/agents.json";
  };
}
