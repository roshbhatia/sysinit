{
  amp = {
    shellAlias = {
      name = "amp";
    };
    label = "Amp";
    module = ./amp.nix;
    context = "~/.config/amp/AGENTS.md";
    skillLoader = true;
    package = "amp-cli";
    glyph = "󰫤";
    command = "amp";
    skillRoot = ".config/amp/skills";
    acp = true;

    gate = "none";
    launch = {
      resumeArgs = [
        "threads"
        "continue"
      ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ ];
        env = { };
      };
    };
  };

  claude = {
    sessionProvider = "claude-jsonl";
    shellAlias = {
      name = "cld";
    };
    label = "Claude Code";
    module = ./claude;
    context = "~/.claude/CLAUDE.md";
    contextStyle = "~/.claude/output-styles/${(import ../lib/output-style.nix).name}.md";
    skillLoader = true;
    package = null;
    glyph = "";
    command = "claude";
    launch = {
      cloud = {
        resume = [ "--cloud" ];
        followup = [
          "-p"
          "--output-format"
          "json"
          "--cloud"
          "{session}"
          "--"
          "{prompt}"
        ];
        submit = [
          "-p"
          "--output-format"
          "json"
          "--environment"
          "{environment}"
          "--cloud"
          "{prompt}"
        ];
        environment = "--environment";
        acknowledgement = "result.success";
        # The native --cloud operand also accepts an existing session ID or URL.
        attachURLPattern = "(?i)^(https?://)?claude[.]ai/code([/?#][^[:space:]]*)?$";
        sessionPattern = "^(session|cse)_[A-Za-z0-9_-]+$";
      };
      remoteControlScope = "session";
      remoteControl.start = [ "--remote-control" ];
      newSessionArgs = [ "--session-id" ];
      # Continues the most recent session in the working directory.
      continueArgs = [ "--continue" ];
      modelFlag = "--model";
      resumeArgs = [ "--resume" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--dangerously-skip-permissions" ];
        env = { };
      };
    };
    skillRoot = ".claude/skills";
    acp = true;

    gate = "claude-json";
  };

  codex = {
    sessionProvider = "codex-app-server";
    shellAlias = {
      name = "cdx";
    };
    label = "Codex";
    module = ./codex.nix;
    context = "~/.codex/AGENTS.md";
    skillLoader = false;
    package = null;
    glyph = "󱗿";
    command = "codex";
    launch = {
      cloud = {
        browse = [
          "agents"
          "--cloud"
        ];
        followup = [
          "exec"
          "resume"
          "--cloud"
          "--json"
          "--"
          "{session}"
          "{prompt}"
        ];
        resume = [
          "resume"
          "--cloud"
        ];
        submit = [
          "exec"
          "--cloud"
          "--json"
          "--env"
          "{environment}"
          "--"
          "{prompt}"
        ];
        environment = "--env";
        acknowledgement = "thread.started";
        sessionPattern = "^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$";
      };
      remoteControlScope = "host";
      remoteControl = {
        start = [
          "remote-control"
          "start"
        ];
        pair = [
          "remote-control"
          "pair"
        ];
        stop = [
          "remote-control"
          "stop"
        ];
      };
      # Continues the most recent session in the working directory.
      continueArgs = [
        "resume"
        "--last"
      ];
      modelFlag = "--model";
      resumeArgs = [ "resume" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--dangerously-bypass-approvals-and-sandbox" ];
        env = { };
      };
    };
    skillRoot = ".claude/skills";
    acp = true;

    gate = "claude-json";
  };

  copilot = {
    sessionProvider = "copilot-cli";
    shellAlias = {
      name = "cpl";
    };
    label = "Copilot";
    module = ./copilot-cli.nix;
    context = "~/.copilot/copilot-instructions.md";
    skillLoader = true;
    package = "github-copilot-cli";
    glyph = "";
    command = "copilot";
    skillRoot = ".copilot/skills";
    acp = true;

    gate = "exit-code";
    launch = {
      resumeArgs = [ "--resume" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--allow-all" ];
        env = { };
      };
    };
  };

  devin = {
    shellAlias = {
      name = "dvn";
    };
    label = "Devin";
    module = ./devin.nix;
    context = "~/.config/devin/AGENTS.md";
    skillLoader = true;
    package = "devin-cli";
    glyph = "󰚩";
    command = "devin";
    skillRoot = ".config/devin/skills";
    acp = true;

    gate = "exit-code";
    launch = {
      resumeArgs = [ "--resume" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [
          "--permission-mode"
          "dangerous"
        ];
        env = { };
      };
    };
  };

  gemini = {
    shellAlias = {
      name = "gmn";
    };
    label = "Gemini";
    module = ./gemini;
    context = "~/.gemini/config/AGENTS.md";
    skillLoader = true;
    package = "antigravity-cli";
    glyph = "󰊭";
    command = "agy";
    skillRoot = ".claude/skills";
    acp = false;

    gate = "exit-code";
    launch = {
      resumeArgs = [ "--conversation" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--dangerously-skip-permissions" ];
        env = { };
      };
    };
  };

  grok = {
    shellAlias.name = "grk";
    label = "Grok Build";
    module = ./grok;
    context = "~/.grok/AGENTS.md";
    skillLoader = true;
    package = "grok-build";
    glyph = "󰚩";
    command = "grok";
    skillRoot = ".claude/skills";
    launch = {
      modelFlag = "--model";
      resumeArgs = [ "--resume" ];
      fullAccess = {
        args = [ "--always-approve" ];
        env = { };
      };
    };
    acp = true;

    gate = "exit-code";
  };

  goose = {
    sessionProvider = "goose-cli";
    shellAlias = {
      name = "gse";
      args = [ "session" ];
    };
    label = "Goose";
    module = ./goose.nix;
    context = "~/.config/goose/.goosehints";
    skillLoader = true;
    package = "goose-cli";
    glyph = "";
    command = "goose";
    launch = {
      startArgs = [ "session" ];
      resumeArgs = [
        "session"
        "--resume"
        "--session-id"
      ];
      # Continues the most recent session in the working directory.
      continueArgs = [
        "session"
        "--resume"
      ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ ];
        env = {
          GOOSE_MODE = "auto";
        };
      };
    };
    skillRoot = ".claude/skills";
    acp = true;

    gate = "none";
  };

  opencode = {
    sessionProvider = "opencode-cli";
    shellAlias = {
      name = "opc";
    };
    label = "OpenCode";
    module = ./opencode;
    context = "~/.config/opencode/AGENTS.md";
    skillLoader = true;
    package = "opencode";
    glyph = "";
    command = "opencode";
    launch = {
      resumeArgs = [ "--session" ];
      # Continues the most recent session in the working directory.
      continueArgs = [ "--continue" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--auto" ];
        env = { };
      };
    };
    skillRoot = ".claude/skills";
    acp = true;

    gate = "none";
  };

  pi = {
    sessionProvider = "pi-jsonl";
    sessionScope = "checkout";
    shellAlias = {
      name = "pii";
    };
    label = "Pi";
    module = ./pi;
    context = "~/.pi/agent/AGENTS.md";
    skillLoader = true;
    package = "pi-coding-agent";
    glyph = "󰏿";
    command = "pi";
    launch = {
      newSessionArgs = [ "--session-id" ];
      resumeArgs = [ "--session" ];
      # Continues the most recent session in the working directory.
      continueArgs = [ "--continue" ];
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [ "--approve" ];
        env = { };
      };
    };
    skillRoot = ".claude/skills";
    acp = true;

    gate = "none";
  };

  strands = {
    sessionProvider = "strands-snapshots";
    sessionScope = "checkout";
    shellAlias = {
      name = "stn";
    };
    label = "Strands";
    module = ./strands.nix;
    context = "~/.strands/cli/config.json";
    contextKey = [
      "profile"
      "instructions"
    ];
    skillLoader = true;
    package = "strands-cli";
    glyph = "S";
    command = "strands";
    skillRoot = ".claude/skills";
    launch = {
      newSessionArgs = [ "--session-id" ];
      # A snapshot indexed under this checkout must reopen its owning store,
      # including when the current profile has since disabled persistence.
      indexedResumeArgs = [
        "--set"
        "session.dir=.agent/sessions"
        "--session"
        "on"
        "--session-id"
      ];
      resumeArgs = [ "--session-id" ];
      modelFlag = "--model";
      # Runs without permission prompts; the shell aliases and session launchers use it.
      fullAccess = {
        args = [
          "--set"
          "interventions=null"
        ];
        env = { };
      };
    };
    acp = true;

    gate = "none";
  };
}
