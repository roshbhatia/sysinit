{
  lib,
  pkgs,
  inputs,
  config,
  ...
}:
let
  skills = import ./skills/render.nix {
    inherit pkgs;
    inherit (config.sysinit.llm) enabledOptInSkills;
  };

  skillFiles = lib.mapAttrs' (
    name: path: lib.nameValuePair ".claude/skills/${name}/SKILL.md" { source = path; }
  ) skills.allSkills;

  skillScriptFiles = lib.mapAttrs' (
    relPath: src:
    lib.nameValuePair ".claude/skills/${relPath}" {
      source = src;
      executable = lib.hasInfix "/scripts/" relPath;
    }
  ) skills.skillExtraFiles;

  astGrepSkillRoot = "${inputs.ast-grep-skills}/ast-grep/skills";
  astGrepSkillFiles = {
    "ast-grep/SKILL.md" = "${astGrepSkillRoot}/ast-grep/SKILL.md";
    "ast-grep/references/rule_reference.md" =
      "${astGrepSkillRoot}/ast-grep/references/rule_reference.md";
    "ast-grep-outline/SKILL.md" = "${astGrepSkillRoot}/outline/SKILL.md";
  };

  vendoredSkillFiles = astGrepSkillFiles // {
    "socratic-tutor/SKILL.md" = "${inputs.janestreet-skills}/socratic-tutor/SKILL.md";
  };

  vendoredSkillFilesFor =
    root:
    lib.mapAttrs' (rel: src: lib.nameValuePair "${root}/${rel}" { source = src; }) vendoredSkillFiles;

  skillFilesFor =
    root:
    lib.mapAttrs' (
      name: path: lib.nameValuePair "${root}/${name}/SKILL.md" { source = path; }
    ) skills.ampSkills
    // lib.mapAttrs' (
      relPath: src:
      lib.nameValuePair "${root}/${relPath}" {
        source = src;
        executable = lib.hasInfix "/scripts/" relPath;
      }
    ) skills.skillExtraFiles
    // vendoredSkillFilesFor root;

  mcpCatalog = import ./lib/mcp-catalog.nix {
    inherit lib;
    inherit (config.sysinit.llm.mcp)
      additionalServers
      suppressedServers
      harnessSuppressedServers
      harnessOverrides
      ;
    routeServer = import ./lib/mcp-routing.nix { inherit lib pkgs; };
  };

  llmLibForCoverage = import ./lib { inherit lib; };

  notify = import ./runtime {
    inherit pkgs lib;
    notificationSettings = config.sysinit.llm.notifications.settings;
    iconOverrides = config.sysinit.llm.notifications.icons;
    notificationAppPath =
      if pkgs.stdenv.hostPlatform.isDarwin then
        "${config.home.homeDirectory}/${config.targets.darwin.copyApps.directory}/CLI Agents.app"
      else
        null;
  };
in
{
  sysinit.llm.instructions.skillRoutes = lib.mkBefore [
    {
      intent = "Show task progress or check in after a verified PR merge, walkthrough, or review";
      skills = [ "progress" ];
    }
    {
      intent = "Code discovery";
      skills = [ "code-search" ];
    }
    {
      intent = "Drive the Rex terminal from the CLI: find or read a pane, run a command beside it, or act in a remote Rex session";
      skills = [ "terminal-rex" ];
    }
    {
      intent = "Run an existing ty shortcut, present a finished plan in Leaf, drive WezTerm from the CLI, or control a Neovim editor";
      skills = [ "terminal-wezterm" ];
    }
    {
      intent = "Register or change a ty shortcut definition, or assess what its registration authorizes";
      skills = [ "terminal-shortcut-authoring" ];
    }
    {
      intent = "Open or reuse a live Neovim working-tree diff in WezTerm (load `terminal-wezterm` as well when targeting a specific pane or preserving focus)";
      skills = [ "review-worktree-diff" ];
    }
    {
      intent = "Continue a saved remote agent session, work in a persistent isolated sandbox, or inspect or evaluate a configured runner. Choose from the task context, even when the user gives no tool name";
      skills = [ "ere-runner" ];
    }
    {
      intent = "Open or resume a remote coding-agent session beside a specific WezTerm pane";
      skills = [
        "ere-runner"
        "terminal-wezterm"
      ];
    }
    {
      intent = "Review or hand off an agent conversation, inspect GitHub PR state or checkpoint changes, or plan a remote shell or native WezTerm attach";
      skills = [ "workflow-route-local" ];
    }
    {
      intent = "Submit or inspect durable queued work linked to a task UUID";
      skills = [ "task-manage" ];
    }
    {
      intent = "Design decisions or agreed implementation plans";
      skills = [ "docs-write-technical" ];
    }
    {
      intent = "Reproduce and fix a defect";
      skills = [ "code-debug" ];
    }
    {
      intent = "Plan and verify checks for a change";
      skills = [ "code-validate-change" ];
    }
    {
      intent = "Resolve unmerged Git index entries";
      skills = [ "resolve-merge-conflicts" ];
    }
    {
      intent = "Review or walk a reviewer through a pull request";
      skills = [ "pr-walkthrough" ];
    }
    {
      intent = "Use a local spec-driven workflow when requested";
      skills = [ "spec-driven-implementation" ];
    }
    {
      intent = "Commits and pull requests";
      skills = [
        "git-write-commit"
        "github-write-pr"
        "github-stack-prs"
      ];
    }
    {
      intent = "Nix builds, input pins, or activation";
      skills = [ "nix-deploy-host" ];
    }
  ];

  imports = [
    ./workflow-tools.nix
    ./skill-tools.nix
    ./gate.nix
    ./acp.nix
    ./harnesses/publish.nix
    ./mcp-servers.nix
    ./computer-use.nix
    ./harnesses
    ../../../../features/review/home.nix
    ../../../../features/terminal-ui/home.nix
    ../../../../features/workspace/home.nix
  ];

  xdg = {
    dataFile = notify.iconFiles;
    configFile = {
      "agent-notify/config.json".source = notify.configFile;
      "agent-notify/schema.json".source = notify.schema;
      "agent-notify/assets.json".source = notify.assetManifest;
      "sysinit/skills.json".source = pkgs.sysinit.writeJSON "skills-catalog.json" {
        roots = lib.unique (map (h: h.skillRoot) (builtins.attrValues (import ./harnesses/registry.nix)));
        descriptions =
          skills.localSkillDescriptions // config.sysinit.llm.instructions.additionalSkillDescriptions;
        resources = builtins.attrNames skills.skillExtraFiles;
      };
      "sysinit/mcp-clients.json".source = pkgs.sysinit.writeJSON "llm-default.json" (
        lib.genAttrs (builtins.attrNames (import ./harnesses/registry.nix)) mcpCatalog.serversFor
      );
    };
  };

  home = {

    sessionPath =
      llmLibForCoverage.commandPath.homeEntriesFor pkgs.stdenv.hostPlatform.isDarwin
        "${config.home.profileDirectory}/bin"
        config.home.homeDirectory;

    file =
      skillFiles
      // skillScriptFiles
      // (vendoredSkillFilesFor ".claude/skills")
      // lib.mergeAttrsList (
        map skillFilesFor (
          lib.remove ".claude/skills" (
            lib.unique (map (h: h.skillRoot) (builtins.attrValues (import ./harnesses/registry.nix)))
          )
        )
      );

    packages = [
      pkgs.meat
      pkgs.sysinit-utils
      pkgs.sysinit-agents
      notify.script
      notify.agentRefine
      notify.promptScript
      notify.focusScript
      notify.reviewScript
      notify.sessionsScript
    ]
    ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin notify.appPackage;
  };

  sysinit.llm.notifications.settings.events.done.enabled = lib.mkDefault false;

  programs.mcp = {
    enable = true;
    inherit (mcpCatalog) servers;
  };
}
