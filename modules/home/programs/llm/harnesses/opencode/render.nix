{
  pkgs,
  lib,
  model ? "openai/gpt-5.5",
  allowedProviders ? null,
}:
let
  llmLib = import ../../lib { inherit lib; };
  sharedKeys = import ../../lib/keys.nix;

  retiredMain = [
    "theme"
    "keybinds"
    "tui"
    "subagent_depth"
    "lsp"
    "autoupdate"
    "provider"
    "permission"
    "plugin"
    "small_model"
    "share"
  ];

  retiredTui = [ ];

  authoritativeTui = [
    "theme"
    "keybinds"
    "leader"
    "mouse"
    "scroll"
    "prompt"
    "session"
    "tabs"
    "diffs"
    "terminal"
    "mini"
    "plugins"
    "attention"
  ];

  authoritative = [
    "mcp"
    "providers"
    "permissions"
    "policies"
    "formatter"
    "plugins"
    "skills"
    "instructions"
    "experimental"
    "compaction"
    "agents"
  ];

  mergeProgram =
    retired:
    let
      dels = lib.concatMapStringsSep " | " (k: ''del(."${k}")'') retired;
      strip = if retired == [ ] then "." else dels;
      repl = lib.concatMapStringsSep "\n        | " (
        k: ''if ($managed|has("${k}")) then ."${k}" = $managed."${k}" else . end''
      ) authoritative;
    in
    ''
      .[1] as $managed
            | (.[0] | ${strip})
            | (. * $managed)
            | ${repl}'';

  permissionRule = action: resource: effect: {
    inherit action resource effect;
  };

  providerAllowed = name: allowedProviders == null || lib.elem name allowedProviders;
in
{
  inherit
    retiredMain
    retiredTui
    authoritativeTui
    authoritative
    mergeProgram
    ;

  retire = retiredMain;
  enforce = authoritative;
  enforceTui = authoritativeTui;

  schemas = pkgs.runCommand "opencode-schemas-local" { nativeBuildInputs = [ pkgs.jq ]; } ''
    mkdir -p "$out"
    for f in config cli; do
      jq 'walk(
            if type == "object" and has("$ref") and (.["$ref"] | startswith("http"))
            then {}
            else .
            end
          )' "${pkgs.opencode}/share/$f.json" > "$out/$f.json"
    done

    jq -e '.additionalProperties == false' "$out/config.json" > /dev/null \
      || { echo "opencode schema localization lost the config additionalProperties" >&2; exit 1; }
    jq -e '.additionalProperties == false' "$out/cli.json" > /dev/null \
      || { echo "opencode schema localization lost the cli additionalProperties" >&2; exit 1; }
  '';

  main = {
    "$schema" = "https://opencode.ai/config.json";
    update = "disable";
    experimental = {
      portable_shell_scanner = true;
    };

    inherit model;

    default_agent = "build";

    compaction = {
      auto = true;
    };

    tool_output = {
      max_lines = 1000;
      max_bytes = 51200;
    };

    instructions = [
      "**/.cursorrules"
      "**/AGENTS.md"
      "**/CLAUDE.md"
      "**/CONSTITUTION.md"
      "**/CONTRIBUTING.md"
      "**/COPILOT.md"
      "**/docs/guidelines.md"
      ".cursor/rules"
      ".sysinit/lessons.md"
    ];

    skills = [ "~/.claude/skills" ];

    permissions = [
      (permissionRule "*" "*" "allow")
    ]
    ++ map (cmd: permissionRule "shell" cmd "deny") llmLib.allowlist.destructiveDenyGlobs;

    # A later policy wins, so the deny comes before the providers it excepts.
    policies = lib.optionals (allowedProviders != null) (
      [ (permissionRule "provider.use" "*" "deny") ]
      ++ map (name: permissionRule "provider.use" name "allow") allowedProviders
    );

    formatter = {
      deadnix = {
        command = [
          "${pkgs.deadnix}/bin/deadnix"
          "--edit"
          "$FILE"
        ];
        extensions = [ ".nix" ];
      };
    };

    plugins = [
      "./plugins/sysinit-edits.js"
      "./plugins/sysinit-output.js"
    ];

    providers = lib.filterAttrs (name: _: providerAllowed name) {
      openai = {
        settings = {
          reasoningEffort = "medium";
          reasoningSummary = "auto";
          textVerbosity = "medium";
          include = [ "reasoning.encrypted_content" ];
          store = false;
        };
        models = {
          "gpt-5.5" = {
            name = "GPT-5.5 (ChatGPT)";
          };
          "gpt-5.3-codex" = {
            name = "GPT-5.3 Codex (ChatGPT)";
          };
          "gpt-5.4-mini" = {
            name = "GPT-5.4 Mini (ChatGPT)";
            settings = {
              reasoningEffort = "low";
            };
          };
        };
      };

      ollama = {
        name = "Ollama (local)";
        settings = {
          baseURL = "http://localhost:11434/v1";
        };
        models = {
          "muse-glimmer:30b-mlx" = {
            name = "Muse Glimmer 30B (MLX)";
            limit = {
              context = 65536;
              output = 8192;
            };
          };
          "qwen3.5:35b-a3b-coding-nvfp4" = {
            name = "Qwen3.5 35B A3B Coding";
            limit = {
              context = 65536;
              output = 8192;
            };
          };
          "gemma4:12b-mlx" = {
            name = "Gemma4 12B (MLX)";
            limit = {
              context = 65536;
              output = 4096;
            };
          };
        };
      };
    };
  };

  tui = {
    "$schema" = "https://opencode.ai/v2/cli.json";
    theme = {
      name = "system";
      mode = "system";
    };
    keybinds = {
      leader = "ctrl+a";
      "diff.open" = "<leader>d";
      "session.half.page.up" = sharedKeys.scroll.halfPageUp;
      "session.half.page.down" = sharedKeys.scroll.halfPageDown;
      "session.first" = sharedKeys.scroll.top;
      "session.last" = sharedKeys.scroll.bottom;
      # The prompt gives up the chords the transcript now scrolls with.
      "input.delete.to.line.start" = "none";
      "input.delete.line" = "none";
      "input.delete" = "delete,shift+delete";
      "app.exit" = "ctrl+c,<leader>q";
    };
    leader.timeout = 2000;
    mouse = true;
    scroll.acceleration = true;
    prompt = {
      editor = true;
      paste = "compact";
      image_preview = true;
    };
    session = {
      sidebar = "auto";
      scrollbar = true;
      thinking = "hide";
      grouping = "auto";
      image_preview = true;
      tps = true;
      markdown = "rendered";
      new_location = "inherit";
      permissions = "autoaccept";
    };
    tabs = {
      mode = "auto";
      scope = "cwd";
      layout = "horizontal";
      indicators = "status";
    };
    diffs = {
      source = "turn";
      wrap = "word";
      tree = true;
      single = true;
      view = "auto";
    };
    terminal = {
      title = true;
      copy = "select";
    };
    mini = {
      thinking = "hide";
      tools = "show";
      shell_output = "show";
      turn_summary = "show";
      footer = "show";
      splash = "show";
      work_spinner = "block-soft-slide";
      mono = false;
      replay = true;
      replay_limit = 200;
    };
    plugins = [
      "./sysinit-diff.js"
    ];

    attention = {
      notifications = false;
      sound = true;
    };
  };
}
