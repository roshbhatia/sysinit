{
  lib,
  pkgs,
  config,
  ...
}:
let
  llmLib = import ../lib { inherit lib; };
  kit = llmLib.harnessKit.mkKit { inherit lib pkgs config; };

  bundledExtensions = {
    # agent-desktop and screen-relay replace its UI automation; see the computer-use skill.
    computercontroller = {
      enabled = false;
      description = "macOS UI automation, web scraping, and office-document tools";
    };
    autovisualiser = {
      enabled = true;
      description = "Render charts and diagrams from data in the transcript";
    };
    memory = {
      enabled = true;
      description = "Goose-local categorized memory store";
    };
    tutorial = {
      enabled = false;
      description = "Built-in goose tutorials";
    };
  };

  mkBundledExtension =
    name: ext:
    mkLocalExtension name {
      inherit (ext) description enabled;
      args = [
        "mcp"
        name
      ];
      cmd = "${pkgs.goose-cli}/bin/goose";
    };

  localExtensions = { };

  gooseName = name: (lib.toUpper (builtins.substring 0 1 name)) + builtins.substring 1 (-1) name;

  mkLocalExtension = name: ext: {
    inherit (ext)
      cmd
      args
      description
      enabled
      ;
    bundled = null;
    env_keys = [ ];
    envs = { };
    name = gooseName name;
    timeout = 300;
    type = "stdio";
  };

  platformExtensions = {
    analyze = true;
    apps = true;
    chatrecall = true;
    code_execution = true;
    developer = true;
    extensionmanager = false;
    scheduler = true;
    skills = true;
    summarize = true;
    summon = true;
    todo = true;
    tom = true;
  };

  gooseMcpServers = kit.mcpServers.serversFor "goose";

  retiredExtensions = [
    "cocoindex"
    "codex-mcp"
    "figma"
    "incident-io"
    "launchdarkly-ai-configs"
    "laurel-ask"
    "lucidchart"
    "orchestrator"
    "supabase"
    "wiz"
    "work-graph"
  ];

  platformName = name: if name == "extensionmanager" then "Extension Manager" else name;

  mkPlatformExtension = name: enabled: {
    inherit enabled;
    bundled = true;
    name = platformName name;
    type = "platform";
  };

  gooseSettings = {
    EDIT_MODE = "vi";
    GOOSE_CLI_BELL = true;
    GOOSE_CLI_MIN_PRIORITY = 0.0;
    GOOSE_CLI_THEME = "ansi";
    GOOSE_SHOW_FULL_OUTPUT = false;
    # Setting an editor opens it for every prompt unless ALWAYS is false; /edit opens it on demand.
    GOOSE_PROMPT_EDITOR = "nvim";
    GOOSE_PROMPT_EDITOR_ALWAYS = false;
    GOOSE_SEARCH_PATHS = llmLib.commandPath.entriesFor pkgs.stdenv.hostPlatform.isDarwin "${config.home.profileDirectory}/bin";
    GOOSE_MODE = "auto";
    active_provider = "claude-acp";

    providers = llmLib.acp.gooseProviders // {
      ollama = {
        configured = false;
        enabled = true;
      };
    };
    GOOSE_TOOLSHIM = false;

    GOOSE_TELEMETRY_ENABLED = true;

    extensions =
      llmLib.mcp.formatForGoose gooseMcpServers
      // lib.mapAttrs mkBundledExtension bundledExtensions
      // lib.mapAttrs mkLocalExtension localExtensions
      // lib.mapAttrs mkPlatformExtension platformExtensions;
  };

  gooseDesktopSettings = {
    disableAutoDownload = true;
    keyboardShortcuts = {
      focusWindow = null;
      quickLauncher = null;
    };
  };

  goosePermissions = {
    user = {
      always_allow = [ "shell" ];
      ask_before = [ ];
      never_allow = [ ];
    };
    smart_approve = {
      always_allow = [ ];
      ask_before = [
        "edit"
        "shell"
        "todo__todo_write"
        "write"
      ];
      never_allow = [ ];
    };
  };
in
{
  xdg.configFile."goose/.goosehints" = {
    text = kit.mkInstructionsWithStyle {
      harness = "goose";
      skillsRoot = "~/.claude/skills";
    };
    force = true;
  };

  home.sessionVariables = {
    CONTEXT_FILE_NAMES = builtins.toJSON [
      "AGENTS.md"
      ".goosehints"
      ".cursorrules"
      "CLAUDE.md"
      "CONSTITUTION.md"
      "CONTRIBUTING.md"
      "COPILOT.md"
    ];
    GOOSE_RECIPE_PATH = "${config.home.homeDirectory}/.config/goose/recipes";
    OLLAMA_HOST = "http://localhost:11434";
  };

  sysinit.managedFiles = {
    goose = {
      path = ".config/goose/config.yaml";
      format = "yaml";
      content = gooseSettings;

      enforce = [
        "GOOSE_MODE"
        "GOOSE_CLI_MIN_PRIORITY"
        "GOOSE_CLI_THEME"
        "GOOSE_SHOW_FULL_OUTPUT"
        "active_provider"
      ]
      ++ map (name: [
        "providers"
        name
        "enabled"
      ]) (builtins.attrNames llmLib.acp.gooseProviders ++ [ "ollama" ])
      ++
        map
          (name: [
            "extensions"
            name
          ])

          (builtins.attrNames bundledExtensions ++ builtins.attrNames localExtensions)
      ++ map (name: [
        "extensions"
        name
        "enabled"
      ]) (builtins.attrNames gooseMcpServers ++ builtins.attrNames platformExtensions);
      retire = [
        "CLAUDE_CODE_COMMAND"
        "GOOSE_PROVIDER"
        "GOOSE_MODEL"
        [
          "providers"
          "claude-code"
        ]
      ]
      ++
        map
          (name: [
            "extensions"
            name
          ])
          (
            lib.unique (
              config.sysinit.llm.mcp.suppressedServers
              ++ (config.sysinit.llm.mcp.harnessSuppressedServers.goose or [ ])
            )
          )
      ++ map (name: [
        "extensions"
        name
      ]) retiredExtensions;
    };

    goose-permission = {
      path = ".config/goose/permission.yaml";
      format = "yaml";
      content = goosePermissions;
      enforce = [ "user" ];
    };
  }
  // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
    goose-desktop = {
      path = "Library/Application Support/Goose/settings.json";
      format = "json";
      content = gooseDesktopSettings;
      enforce = [
        "disableAutoDownload"
        [
          "keyboardShortcuts"
          "focusWindow"
        ]
        [
          "keyboardShortcuts"
          "quickLauncher"
        ]
      ];
    };
  };

}
