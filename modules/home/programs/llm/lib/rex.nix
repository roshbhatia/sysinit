# What `rex skill setup` installs, reproduced because Nix owns the target files.
# `rex skill status` compares the skill and each hook byte for byte, so keep
# this text identical to Rex's own; checks/agents/rex-integration.nix runs that
# command against these values.
{ lib }:
let
  # Agents label the Rex session after their task. Rex writes no flag for this
  # choice and `--feature-session-naming=false` for the other.
  sessionNaming = true;
  feature = lib.optionalString (!sessionNaming) " --feature-session-naming=false";
  sessionStart = agent: {
    type = "command";
    command = "/bin/sh -c 'rex __internal session-start --agent ${agent}${feature} 2>/dev/null || true'";
    timeout = 5;
  };
in
{
  skill = rec {
    name = "rex";
    description = "Use the rex CLI to manage Rex sessions, open tabs, arrange panes, run commands, inspect terminal output, and control connected Rex apps.";
    # Rex reads these two roots; `.agents/skills` serves Codex, OpenCode, and Pi.
    roots = [
      ".claude/skills"
      ".agents/skills"
    ];
    text = ''
      ---
      name: ${name}
      description: ${description}
      metadata:
        rex-stub: "2"
      ---
      <!-- Installed by "rex skill setup". Remove it with "rex skill remove". -->

      Run `rex __internal skill${feature}` and follow the guide it prints. The guide comes from
      the installed Rex CLI, so it describes the commands available in that version.

      If the command fails, the installed Rex version predates the guide. Start with
      `rex whoami --json`, then use `rex --help` and `rex COMMAND --help`.
    '';
  };

  # Rex accepts its hook only in a group without a matcher.
  hooks = {
    claude.SessionStart = [ { hooks = [ (sessionStart "claude") ]; } ];
    codex.SessionStart = [
      {
        hooks = [
          (sessionStart "codex" // { statusMessage = "Loading Rex terminal context"; })
        ];
      }
    ];
  };
}
