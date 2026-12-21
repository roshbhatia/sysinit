{
  config,
  lib,
  pkgs,
  ...
}:
let
  registry = import ./registry.nix;
  agents = lib.mapAttrsToList (
    name: h:
    {
      inherit name;
      inherit (h)
        label
        glyph
        command
        acp
        context
        skillRoot
        skillLoader
        ;
    }
    // {
      contextKey = h.contextKey or [ ];
      contextStyle = h.contextStyle or null;
      launch = h.launch or { };
      sessionProvider = h.sessionProvider or null;
      sessionScope = h.sessionScope or "host";
    }
  ) registry;
  instructionRows = lib.mapAttrsToList (
    _name: h:
    "| ${h.label} | `${h.context}`"
    + lib.optionalString ((h.contextKey or [ ]) != [ ]) " at `${lib.concatStringsSep "." h.contextKey}`"
    + " | ${if h ? contextStyle then "`${h.contextStyle}`" else "Included in instructions"} |"
  ) registry;
in
{

  xdg.configFile."sysinit/agents.json".source = pkgs.sysinit.writeJSON "harnesses-publish.json" {
    version = 2;
    agents = lib.sort (a: b: a.name < b.name) agents;
    favorites = config.sysinit.llm.agentFavorites;
    inherit (config.sysinit.llm) localOnlyRepositories;
  };

  xdg.configFile."sysinit/instructions.md".text = ''
    # Agent instruction locations

    Shared working rules: `modules/home/programs/llm/lib/instructions.nix`.
    Shared output style: `modules/home/programs/llm/lib/output-style.nix`.
    Edit these Nix sources in sysinit; activation generates the harness files below.
    Claude loads its output style separately. Other harnesses receive it in their instructions.
    This table is generated from the harness registry.

    | Harness | Instructions | Output style |
    | --- | --- | --- |
    ${lib.concatStringsSep "\n" instructionRows}
  '';
}
