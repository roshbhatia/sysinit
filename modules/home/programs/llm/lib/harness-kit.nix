{
  mkKit =
    {
      lib,
      pkgs,
      config,
    }:
    let

      llmLib = {
        instructions = import ./instructions.nix { inherit lib; };
      };
      skillsLib = import ../skills/render.nix {
        inherit pkgs;
        inherit (config.sysinit.llm) enabledOptInSkills;
      };
      mcpServers = import ./mcp-catalog.nix {
        inherit lib;
        routeServer = import ./mcp-routing.nix { inherit lib pkgs; };
        inherit (config.sysinit.llm.mcp)
          additionalServers
          suppressedServers
          harnessSuppressedServers
          harnessOverrides
          ;
      };
    in
    {
      inherit llmLib skillsLib mcpServers;

      # The per-turn review link hook. It reads Claude Code's hook payload and
      # answers a turn that changed files with a `systemMessage`.
      reviewHook =
        {
          harness,
          autoOpen ? false,
        }:
        "${config.home.profileDirectory}/bin/agent-review-link --hook --harness ${harness}"
        + lib.optionalString autoOpen " --auto-open";

      mkInstructions =
        {
          harness,
          skillsRoot,
          extraSections ? [ ],
        }:
        llmLib.instructions.makeInstructions {
          localSkillDescriptions =
            skillsLib.localSkillDescriptions // config.sysinit.llm.instructions.additionalSkillDescriptions;
          extraSections = config.sysinit.llm.instructions.extraSections ++ extraSections;
          inherit harness skillsRoot;
          skillRoutes = config.sysinit.llm.instructions.skillRoutes;
        };

      mkInstructionsWithStyle =
        {
          harness,
          skillsRoot,
          extraSections ? [ ],
        }:
        llmLib.instructions.makeInstructionsWithStyle {
          localSkillDescriptions =
            skillsLib.localSkillDescriptions // config.sysinit.llm.instructions.additionalSkillDescriptions;
          extraSections = config.sysinit.llm.instructions.extraSections ++ extraSections;
          inherit harness skillsRoot;
          skillRoutes = config.sysinit.llm.instructions.skillRoutes;
        };
    };
}
