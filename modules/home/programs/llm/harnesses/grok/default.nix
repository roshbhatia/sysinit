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
  worklogHook = llmLib.worklog.mkHook { inherit pkgs config; };
  reviewHook = {
    hooks = [
      {
        type = "command";
        command = kit.reviewHook { harness = "grok"; };
        timeout = 30;
      }
    ];
  };
  gateHook = "${lib.getExe pkgs.nushell} --no-config-file --stdin ${./gate-hook.nu} ${lib.getExe pkgs.gate-cli}";

  mkHook = command: {
    hooks = [
      {
        type = "command";
        inherit command;
      }
    ];
  };
  hooks = {
    UserPromptSubmit = [
      (mkHook "${profileBin}/agent-state grok working submit")
      (mkHook gateHook)
      reviewHook
    ];
    PreToolUse = [
      {
        hooks = [
          {
            type = "command";
            command = gateHook;
            timeout = 10;
            failClosed = true;
          }
        ];
      }
    ];
    PostToolUse = [ (mkHook gateHook) ];
    Stop = [
      (mkHook ''${profileBin}/agent-state grok done "your move"'')
      reviewHook
    ];
    SessionEnd = [
      (mkHook worklogHook)
    ];
  };
in
{
  sysinit.managedFiles.grok = {
    path = ".grok/config.toml";
    format = "toml";
    content = {
      compat = {
        claude = {
          agents = false;
          hooks = false;
          mcps = false;
        };
        cursor = {
          hooks = false;
          mcps = false;
          rules = false;
        };
      };
      permission.deny = llmLib.allowlist.formatForClaude llmLib.allowlist.destructiveDenyGlobs;
      mcp_servers = llmLib.mcp.formatForCursor (kit.mcpServers.serversFor "grok");
      ui = {
        vim_mode = true;
        # Follow the terminal palette, which carries the per-host colours.
        theme = "terminal";
        auto_dark_theme = "terminal";
        auto_light_theme = "terminal";
      };
    };
    enforce = [
      [
        "compat"
        "claude"
        "hooks"
      ]
      [
        "compat"
        "claude"
        "mcps"
      ]
      [
        "compat"
        "cursor"
        "hooks"
      ]
      [
        "compat"
        "cursor"
        "mcps"
      ]
      [
        "permission"
        "deny"
      ]
    ];
  };

  home.file.".grok/AGENTS.md".text = kit.mkInstructionsWithStyle {
    harness = "grok";
    skillsRoot = "~/.claude/skills";
  };
  home.file.".grok/hooks/sysinit.json".source = pkgs.sysinit.writeJSON "grok-hooks.json" {
    inherit hooks;
  };
}
