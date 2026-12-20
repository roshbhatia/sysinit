{
  lib,
  pkgs,
  profileBin,
}:
let
  guards = import ./guards.nix { inherit lib; };
  preToolUse = guards.mkGateHookScript {
    inherit pkgs;
    name = "codex-gate-hook";
    harness = "codex";
    event = "PreToolUse";
  };
  gate =
    event:
    guards.mkGateHookScript {
      inherit pkgs event;
      name = "gate-hook-codex-${lib.toLower event}";
      harness = "codex";
    };
  commandHook = command: {
    type = "command";
    inherit command;
  };
  reviewHook = commandHook "${profileBin}/agent-review-link --hook --harness codex --auto-open";
in
{
  packages = [
    preToolUse
    (gate "PostToolUse")
    (gate "UserPromptSubmit")
  ];
  hooks = {
    SessionStart = [
      {
        hooks = [
          ((commandHook "${profileBin}/wezterm-agent-context") // { timeout = 3; })
          (
            (commandHook "${profileBin}/rex __internal session-start --agent codex --feature-session-naming=false")
            // {
              timeout = 5;
            }
          )
        ];
      }
    ];
    PreToolUse = [
      { hooks = [ (commandHook "${profileBin}/codex-gate-hook") ]; }
      {
        matcher = "^apply_patch$";
        hooks = [ reviewHook ];
      }
    ];
    PostToolUse = [
      { hooks = [ (commandHook "${profileBin}/gate-hook-codex-posttooluse") ]; }
      {
        matcher = "^apply_patch$";
        hooks = [ reviewHook ];
      }
    ];
    UserPromptSubmit = [
      {
        hooks = [
          (commandHook "${profileBin}/agent-state codex working submit")
          (commandHook "${profileBin}/gate-hook-codex-userpromptsubmit")
          reviewHook
        ];
      }
    ];
    Stop = [
      {
        hooks = [
          (commandHook "${profileBin}/agent-notify codex done ${profileBin}/agent-focus")
          (commandHook "${profileBin}/agent-state codex done \"your move\"")
          reviewHook
        ];
      }
    ];
  };
}
