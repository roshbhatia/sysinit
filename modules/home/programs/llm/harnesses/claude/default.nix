{
  lib,
  pkgs,
  config,
  ...
}:
let
  llmLib = import ../../lib { inherit lib; };
  kit = llmLib.harnessKit.mkKit { inherit lib pkgs config; };

  profileBin = "${config.home.profileDirectory}/bin";
  rexIntegration = import ../../lib/rex.nix { inherit lib; };
  sharedKeys = import ../../lib/keys.nix;
  reviewHook = kit.reviewHook {
    harness = "claude";
    autoOpen = true;
  };
  commandPath =
    llmLib.commandPath.renderHomeFor pkgs.stdenv.hostPlatform.isDarwin profileBin
      config.home.homeDirectory;
  worklogHook = llmLib.worklog.mkHook { inherit pkgs config; };

  defaultInstructions = kit.mkInstructions {
    harness = "claude";
    skillsRoot = "~/.claude/skills";
  };

  gateHook =
    event:
    llmLib.guards.mkGateHook {
      inherit pkgs event;
      harness = "claude";
    };

  slackGuardScript =
    let
      sendNowTools = lib.filter (
        t: !(lib.hasSuffix "schedule_message" t)
      ) llmLib.allowlist.slackSendTools;
      scheduleTools = lib.filter (lib.hasSuffix "schedule_message") llmLib.allowlist.slackSendTools;
    in
    pkgs.sysinit.writeShellApplication {
      name = "claude-slack-guard";
      runtimeInputs = [ pkgs.jq ];
      bashOptions = [ ];
      text = ''
        send_now_tools=${lib.escapeShellArg (builtins.toJSON sendNowTools)}
        schedule_tools=${lib.escapeShellArg (builtins.toJSON scheduleTools)}
        allowed_channels=${lib.escapeShellArg (builtins.toJSON slackAllowedChannels)}

        ${builtins.readFile ./slack-guard.sh}
      '';
    };

  slackToolMatcher = lib.concatStringsSep "|" llmLib.allowlist.slackSendTools;

  steOutputStyle = kit.llmLib.instructions.outputStyle.claude;

  subagents = kit.llmLib.instructions.subagentDefs (config.sysinit.llm.optionalSubagents or [ ]);

  disabledBuiltinServers = config.sysinit.llm.mcp.disabledBuiltinServers;
  slackAllowedChannels = config.sysinit.llm.mcp.slackAllowedSendChannels;

  # Oh My Posh decodes the context percentages as integers and renders nothing
  # when Claude Code sends a fraction, so they are floored on the way in.
  statusLinePercentages = "(.context_window | objects | .used_percentage, .remaining_percentage | numbers) |= floor";

  claudeMcpServers = lib.mapAttrs (
    name: server:
    lib.hm.mcp.transformMcpServer {
      server = removeAttrs server [ "type" ];
      exclude = [
        "enabled"
        "timeout"
      ];
      extraTransforms = [
        lib.hm.mcp.addType
        (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; })
      ];
    }
  ) (kit.mcpServers.serversFor "claude");
in
{
  imports = [ ./mods.nix ];

  programs.claude-code = {
    enable = true;
    enableMcpIntegration = false;
    mcpServers = claudeMcpServers;

    settings = {
      env = {
        PATH = commandPath;
        CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS = "1";
        DISABLE_AUTOUPDATER = "1";

        CLAUDE_CODE_ENABLE_TELEMETRY = "1";
        CLAUDE_CODE_ENHANCED_TELEMETRY_BETA = "1";
        OTEL_TRACES_EXPORTER = "otlp";
        OTEL_METRICS_EXPORTER = "otlp";
        OTEL_LOGS_EXPORTER = "otlp";
        OTEL_EXPORTER_OTLP_PROTOCOL = "http/json";
        OTEL_EXPORTER_OTLP_ENDPOINT = "http://127.0.0.1:4318";

        OTEL_LOG_USER_PROMPTS = "1";
      };

      teammateMode = "in-process";
      spinnerTipsEnabled = false;

      sandbox = {
        enabled = false;
      };

      permissions = {
        defaultMode = "bypassPermissions";
        allow =
          llmLib.allowlist.formatForClaude llmLib.allowlist.tierA
          ++ llmLib.allowlist.formatForClaude llmLib.allowlist.tierB
          ++ llmLib.allowlist.tierMcp
          ++ (config.sysinit.llm.mcp.harnessAllowedTools.claude or [ ]);
      };

      fileCheckpointingEnabled = true;
      model = "claude-opus-5-6";
      effortLevel = "high";
      autoMemoryEnabled = true;
      outputStyle = kit.llmLib.instructions.outputStyle.name;

      editorMode = "vim";

      statusLine = {
        type = "command";
        command = "${lib.getExe pkgs.jq} -c '${statusLinePercentages}' | ${lib.getExe config.programs.oh-my-posh.package} claude --config ${config.xdg.configHome}/oh-my-posh/claude.json";
        padding = 0;
      };

      tui = "fullscreen";

      autoCompactEnabled = true;

      disableClaudeAiConnectors = true;

      extraKnownMarketplaces = {
        openai-codex = {
          source = {
            source = "github";
            repo = "openai/codex-plugin-cc";
          };
        };
        claude-plugins-official = {
          source = {
            source = "github";
            repo = "anthropics/claude-plugins-official";
          };
        };
      };

      enabledPlugins = {
        "codex@openai-codex" = true;
        "gopls-lsp@claude-plugins-official" = true;
        "typescript-lsp@claude-plugins-official" = true;
        "pyright-lsp@claude-plugins-official" = true;
        "lua-lsp@claude-plugins-official" = true;
      };

      hooks = {
        UserPromptSubmit = [
          {
            matcher = "";
            hooks = [
              {
                type = "command";
                command = gateHook "UserPromptSubmit";
              }
              {
                type = "command";
                command = reviewHook;
              }
            ];
          }
        ];
        PreToolUse = [
          {
            matcher = "^(ExitPlanMode|Edit|Write|MultiEdit|NotebookEdit)$";
            hooks = [
              {
                type = "command";
                command = reviewHook;
              }
            ];
          }
          {

            matcher = "";
            hooks = [
              {
                type = "command";
                command = gateHook "PreToolUse";
              }
            ];
          }
          {
            matcher = slackToolMatcher;
            hooks = [
              {
                type = "command";
                command = "${lib.getExe slackGuardScript}";
              }
            ];
          }
        ];
        PostToolUse = [
          {
            matcher = "";
            hooks = [
              {
                type = "command";
                command = gateHook "PostToolUse";
              }
            ];
          }
          {
            matcher = "Edit|Write|MultiEdit|NotebookEdit";
            hooks = [
              {
                type = "command";
                command = reviewHook;
              }
            ];
          }
        ];
        PostToolUseFailure = lib.optionals (pkgs.gate-cli.supportsPostToolUseFailure or false) [
          {
            matcher = "Agent|Task";
            hooks = [
              {
                type = "command";
                command = gateHook "PostToolUseFailure";
              }
            ];
          }
        ];
        SubagentStart = [
          {

            matcher = "";
            hooks = [
              {
                type = "command";
                command = gateHook "SubagentStart";
              }
            ];
          }
        ];
        SessionStart = [
          {

            matcher = "startup|clear|compact";
            hooks = [
              {
                type = "command";
                command = gateHook "SessionStart";
              }
            ];
          }
        ]
        ++ rexIntegration.hooks.claude.SessionStart;
        SessionEnd = [
          {
            matcher = "";
            hooks = [
              {
                type = "command";
                command = worklogHook;
                async = true;
              }
            ];
          }
        ];
        Stop = [
          {
            matcher = "";
            hooks = [
              {

                type = "command";
                command = gateHook "Stop";
              }
              {
                type = "command";
                command = reviewHook;
              }
            ];
          }
        ];
      };
    };

    context = defaultInstructions;

    agents = lib.mapAttrs (
      name: agentConfig:
      kit.llmLib.instructions.formatSubagentAsMarkdown {
        inherit name;
        config = agentConfig;
        harness = "claude";
      }
    ) subagents;
  };

  # Half-page scroll already uses the shared keys; Claude Code keeps ctrl+d
  # for exit outside a scrollable view.
  home.file.".claude/keybindings.json".text = builtins.toJSON {
    "\$schema" = "https://www.schemastore.org/claude-code-keybindings.json";
    "\$docs" = "https://code.claude.com/docs/en/keybindings";
    bindings =
      map
        (context: {
          inherit context;
          bindings = {
            ${sharedKeys.scroll.top} = "scroll:top";
            ${sharedKeys.scroll.bottom} = "scroll:bottom";
          };
        })
        [
          "Scroll"
          "Transcript"
        ];
  };

  home.file.".claude/output-styles/sysinit-ste.md" = {
    text = steOutputStyle;
    force = true;
  };

  sysinit.managedFiles = {
    claude-json = {
      enable = disabledBuiltinServers != [ ];
      path = ".claude.json";
      format = "json";
      content = lib.optionalAttrs (disabledBuiltinServers != [ ]) {
        disabledMcpServers = disabledBuiltinServers;
      };
      enforce = lib.optional (disabledBuiltinServers != [ ]) "disabledMcpServers";
      createIfMissing = false;
    };

    claude-desktop = {
      enable = pkgs.stdenv.hostPlatform.isDarwin;
      path = "Library/Application Support/Claude/claude_desktop_config.json";
      format = "json";
      content.preferences = {
        quickEntryShortcut = "off";
        quickEntryDictationShortcut = "off";
      };
      enforce = [
        [
          "preferences"
          "quickEntryShortcut"
        ]
        [
          "preferences"
          "quickEntryDictationShortcut"
        ]
      ];
    };
  };
}
