{ lib }:
let
  subagents = import ../subagents { inherit lib; };
  vocab = import ./vocab.nix { inherit lib; };
  outputStyle = import ./output-style.nix;

  formatSkillsBlock =
    skills:
    let
      names = builtins.attrNames skills;
    in
    if names == [ ] then
      "(no skills registered)"
    else
      "Available: " + builtins.concatStringsSep ", " (map (name: "`${name}`") names);

  registry = import ../harnesses/registry.nix;
  harnessesWithoutSkillLoader = builtins.attrNames (
    lib.filterAttrs (_name: harness: !harness.skillLoader) registry
  );

  contextRules = ''
    - Work toward the requested outcome and its acceptance criteria. Choose the tools and sequence that fit the work. Preserve steps whose order affects correctness or approval.
    - Read applicable repository guidance, active changes, and relevant lessons before editing. Load the skills that help with the task.
    - Make the smallest complete change that fits the repository. Use the native owner for state and actions. Validate inputs at the owning boundary.
    - Use the repository's Nix shell and edit managed sources. In sysinit and sysinit.laurel, use Nix-pinned Nushell for new or substantially changed scripts. Migrate Python, or document and defer a conversion that needs a separate utility.
    - Preserve Git history and hooks. Reuse the task worktree and load `workspace-manage` before creating or cleaning worktrees. Get permission for type suppressions, emojis, and vendored upstream updates.
    - Match the surrounding code's names and comment density. Explain non-obvious constraints where readers need them.
    - Verify the finished work against the acceptance criteria. Run required repository checks and add targeted checks when they resolve a material uncertainty. Report observed results and limits.
    - Investigate unexpected errors before retrying. Report the specific blocker when work cannot continue, including any timing or resource limit that affects the result.
  '';
  autonomyRules = ''
    ## Decisions and approval

    Take reversible steps within the request, then show the result. Use inspection or a bounded check to resolve factual uncertainty.
    Ask before irreversible or hard-to-reverse effects unless the user already authorized that action and scope.
    Reversibility alone does not authorize unrelated work or external messages.

    Before adding complexity for a speculative or vanishingly unlikely race or security edge case, explain the concrete failure mode, likelihood, and complexity cost to the user and get their buy-in.
    Do not silently expand scope for theoretical robustness.

    Reserve questions for missing decisions that materially change the outcome, including taste and product choices.
    Ask one decision at a time, give a recommendation, and use the harness's question tool when available.
    If a requested or default tool would add a concrete problem without helping the task,
    say what would go wrong and use the simpler path when it meets the same goal.
    If the alternative changes the result the user asked for, explain the tradeoff and ask.

    Keep approval valid for the work it covers.
    Delegate when authorized and when separate context or execution helps. Give the {{agent}} the user's exact authorization and scope.
    Revisit approval only when new evidence changes the action, scope, or consequences; explain what changed.
    Investigate failed checks and fix them within the approved scope before proceeding.
  '';

  makeInstructions =
    {
      harness,
      localSkillDescriptions,
      skillsRoot ? "~/.claude/skills",
      extraSections ? [ ],
      skillRoutes ? [ ],
    }:
    let
      skillsList = formatSkillsBlock localSkillDescriptions;
      loaderNote = lib.optionalString (builtins.elem harness harnessesWithoutSkillLoader) ''

        Skills live at `${skillsRoot}/<name>/SKILL.md`. Read a matching skill directly.

        ${skillsList}
      '';
      extraText = section: ''

        ## ${section.title}

        ${section.body}
      '';
      extras = builtins.concatStringsSep "\n" (map extraText extraSections);
      base = ''
        ${autonomyRules}

        ## Working rules

        ${contextRules}

        ${loaderNote}

        ## Skill selection

        Prefer managed skills at `${skillsRoot}` when catalogs conflict. Use the skill that owns
        the outcome and load relevant supporting guidance. Skill selection does not grant authorization.
        ${lib.concatMapStringsSep "\n" (
          route: "- ${route.intent}: ${lib.concatStringsSep ", " (map (name: "`${name}`") route.skills)}."
        ) skillRoutes}

        ## Local planning

        ${lib.trim (builtins.readFile ../skills/_shared/local-planning.md)}

        ## Shared tasks

        For durable multi-step work, load `workflow-route-local` and `task-manage`, inspect
        relevant tasks, and record agreed work, blockers, and verified completion by UUID.
        Bounded delegates use the supplied task and return evidence without taking over
        its lifecycle. Delegation and queue selection do not grant authorization.
        Choose the tool from the task even when the user gives no tool name. Run a one-off check directly.
        Use Scaffold on the control-plane host for code mode when a reusable TypeScript workflow needs typed tool results, branching, or recovery.
        Use Ere for a persistent runner and `agents` to inspect or resume an existing conversation.
        Reuse the existing run or session. Queue a command only when its scheduling needs a separate attempt.
      '';
    in
    vocab.applyVocab harness (base + lib.optionalString (extraSections != [ ]) "\n${extras}");

  outputStyleRules = outputStyle.rules;

  makeInstructionsWithStyle = args: ''
    ${makeInstructions args}
    ## Output Style

    ${outputStyleRules}
  '';
in
{
  inherit
    makeInstructions
    makeInstructionsWithStyle
    outputStyleRules
    outputStyle
    ;
  inherit (subagents) formatSubagentAsMarkdown;
  subagentDefs =
    optional:
    lib.getAttrs (lib.unique (
      [
        "code-reviewer"
        "review-mediator"
      ]
      ++ optional
    )) subagents;
}
