{
  lib,
  pkgs,
  config,
  ...
}:
let
  llmLib = import ../../lib { inherit lib; };
  themeLib = import ../../../../../../features/theme/colors.nix { inherit lib; };
  kit = llmLib.harnessKit.mkKit { inherit lib pkgs config; };

  disabledMcpServers = [ ];

  schemaDir = "${render.schemas}";

  defaultInstructions = kit.mkInstructionsWithStyle {
    harness = "opencode";
    skillsRoot = "~/.claude/skills";
  };

  render = import ./render.nix (
    {
      inherit pkgs lib;
    }
    // lib.optionalAttrs (themeLib.enabled config) {
      colors = themeLib.colorsOf config;
      inherit (config.sysinit.theme) appearance;
    }
    // (config.sysinit.llm.opencode or { })
  );
  rewriter = import ../../runtime/output-rewrite { inherit pkgs lib; };
  plugins = pkgs.runCommand "opencode-sysinit-plugins" { nativeBuildInputs = [ pkgs.bun ]; } ''
    cp -r ${./plugins} ./plugins
    chmod -R u+w ./plugins
    substituteInPlace ./plugins/sysinit-output.ts --replace-fail '@rewriter@' '${lib.getExe rewriter}'
    bun build --external solid-js ./plugins/sysinit-session.ts ./plugins/sysinit-edits.ts ./plugins/sysinit-output.ts ./plugins/sysinit-diff.ts --target=bun --outdir "$out"
  '';

  opencodeConfig = render.main // {
    mcp = llmLib.mcp.formatForOpencode disabledMcpServers (kit.mcpServers.serversFor "opencode");

  };

  themeFiles = lib.mapAttrs' (
    name: theme:
    lib.nameValuePair "opencode/themes/${name}.json" {
      source = pkgs.sysinit.writeJSON "opencode-theme-${name}.json" theme;
    }
  ) render.themes;

  subagentFiles = lib.mapAttrs' (
    name: agentConfig:
    lib.nameValuePair "opencode/agents/${name}.md" {
      text = llmLib.instructions.formatSubagentAsMarkdown {
        inherit name;
        config = agentConfig;
        harness = "opencode";
      };
    }
  ) (llmLib.instructions.subagentDefs (config.sysinit.llm.optionalSubagents or [ ]));

in
{
  sysinit.managedFiles = {
    opencode = {
      path = ".config/opencode/opencode.json";
      format = "json";
      content = opencodeConfig;
      schema = null;
      inherit (render) enforce retire;
    };
    opencode-tui = {
      path = ".config/opencode/cli.json";
      format = "json";
      content = render.tui;
      schema = "${schemaDir}/cli.json";
      enforce = render.enforceTui;
      retire = render.retiredTui;
    };
  };

  xdg.configFile = lib.mkMerge [
    {
      # The CLI loads a terminal plugin only from a directory; the server takes a file.
      "opencode/plugins/sysinit-session/tui.js".source = "${plugins}/sysinit-session.js";
      "opencode/plugins/sysinit-diff/tui.js".source = "${plugins}/sysinit-diff.js";
      # The CLI compiles a directory plugin's JSX itself.
      "opencode/plugins/sysinit-review/tui.tsx".source = ./plugins/sysinit-review.tsx;
      "opencode/plugins/sysinit-output.js".source = "${plugins}/sysinit-output.js";
      "opencode/plugins/sysinit-edits.js".source = "${plugins}/sysinit-edits.js";
      "carapace/bridge/zsh/.zshrc".text = lib.mkAfter ''
        fpath=(${pkgs.opencode}/share/zsh/site-functions $fpath)
        autoload -Uz _opencode
        compdef _opencode opencode opencode2
      '';
      "carapace/specs/opencode.yaml".text = ''
        name: opencode
        description: OpenCode v2 terminal agent
        parsing: disabled
        completion:
          positionalany: ["$carapace.bridge.Zsh([opencode])"]
      '';
      "carapace/specs/opencode2.yaml".text = ''
        name: opencode2
        description: OpenCode v2 terminal agent
        parsing: disabled
        completion:
          positionalany: ["$carapace.bridge.Zsh([opencode])"]
      '';
      "opencode/AGENTS.md" = {
        text = defaultInstructions;
        force = true;
      };
    }
    themeFiles
    subagentFiles
  ];

}
