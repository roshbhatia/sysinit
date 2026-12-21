{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  temporalCli = inputs.scaffold.inputs.nixpkgs.legacyPackages.${system}.temporal-cli;
  # temporal-cli also ships bin/test, which would shadow /bin/test on PATH.
  temporal = pkgs.runCommand "temporal-${temporalCli.version}" { meta.mainProgram = "temporal"; } ''
    mkdir -p "$out/bin"
    ln -s ${temporalCli}/bin/temporal "$out/bin/temporal"
    ln -s ${temporalCli}/share "$out/share"
  '';
  skills = {
    scaffold-author = inputs.scaffold + "/skills/scaffold-author/SKILL.md";
    scaffold-operate = inputs.scaffold + "/skills/scaffold-operate/SKILL.md";
  };
  frontmatter = import ./lib/frontmatter.nix { inherit lib; };
  roots = lib.unique (map (h: h.skillRoot) (builtins.attrValues (import ./harnesses/registry.nix)));

in
{
  sysinit.llm.instructions = {
    additionalSkillDescriptions = lib.mapAttrs (
      name: path: (frontmatter.parse name (builtins.readFile path)).attrs.description
    ) skills;
    skillRoutes = [
      {
        intent = "Compose tools in TypeScript as a reusable Scaffold workflow, or write steps that need recovery";
        skills = [ "scaffold-author" ];
      }
      {
        intent = "Start, inspect, retry or replay a durable workflow";
        skills = [ "scaffold-operate" ];
      }
    ];
  };
  home = {
    file = lib.mergeAttrsList (
      map (
        root:
        lib.mapAttrs' (name: path: lib.nameValuePair "${root}/${name}/SKILL.md" { source = path; }) skills
      ) roots
    );
    packages = lib.optionals config.sysinit.llm.scaffold.enable [
      temporal
      inputs.scaffold.packages.${system}.default
      (pkgs.callPackage (inputs.scaffold + "/extras/agents-session") { })
    ];
  };
}
