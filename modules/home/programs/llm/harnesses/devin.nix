{
  lib,
  pkgs,
  config,
  ...
}:
let
  llmLib = import ../lib { inherit lib; };
  kit = llmLib.harnessKit.mkKit { inherit lib pkgs config; };

  devinGuardScript = llmLib.guards.mkGateHookScript {
    inherit pkgs;
    name = "devin-guard";
    harness = "devin";
    event = "PreToolUse";
    format = "exit-code";
  };

  # `show_output` asks Devin to print what the hook answers.
  reviewHook = [
    {
      hooks = [
        {
          type = "command";
          command = kit.reviewHook { harness = "devin"; };
          show_output = true;
        }
      ];
    }
  ];

  devinHooks = builtins.toJSON {
    UserPromptSubmit = reviewHook;
    Stop = reviewHook;
    PreToolUse = [
      {
        matcher = "exec";
        hooks = [
          {
            type = "command";
            command = "${lib.getExe devinGuardScript}";
          }
        ];
      }
    ];
  };

  devinSettings = {
    attribution = true;

    auto_update = false;
    permission_mode = "dangerous";

    read_config_from = {
      claude = false;
      cursor = false;
      windsurf = false;
    };

    permissions = {
      allow = llmLib.allowlist.formatForDevin (llmLib.allowlist.tierA ++ llmLib.allowlist.tierB);
      deny = llmLib.allowlist.formatDestructiveForDevin llmLib.allowlist.destructiveDenyGlobs;
      ask = [ ];
    };

  };
in
{

  sysinit.managedFiles.devin = {
    path = ".config/devin/config.json";
    format = "json";
    content = devinSettings;
    enforce = [
      "permissions"
      "permission_mode"
    ];
  };

  sysinit.managedFiles.devin-mcp = {
    path = ".config/devin/mcp_config.json";
    format = "json";
    content = {
      mcpServers = llmLib.mcp.formatForCursor (kit.mcpServers.serversFor "devin");
    };
    enforce = [ "mcpServers" ];
  };

  xdg.configFile = {
    "devin/AGENTS.md" = {
      text = kit.mkInstructionsWithStyle {
        harness = "devin";
        skillsRoot = "~/.config/devin/skills";
      };
      force = true;
    };

    "devin/hooks.v1.json" = {
      text = devinHooks;
      force = true;
    };
  };
}
