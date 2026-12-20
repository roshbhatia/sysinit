{ pkgs, nuFunctions }:
let
  inherit (pkgs) lib;
  nuCheck = import ../lib/nushell.nix { inherit pkgs; };
in
{
  task-commands = import ./task-commands.nix { inherit pkgs; };

  mail-actions = import ./mail.nix { inherit pkgs; };

  mail-sync = nuCheck {
    name = "mail-sync";
    script = ./mail-sync.nu;
    arguments = [ ../../features/mail/email.nu ];
    inputs = [ pkgs.notmuch ];
  };

  git-ai-integration = import ./git-ai-integration.nix { inherit pkgs; };

  git-ai-maintenance = import ./git-ai-maintenance.nix { inherit pkgs; };

  tq = import ./tq.nix { inherit pkgs; };

  tq-browser = import ./tq-browser.nix { inherit pkgs; };

  devbox-picker = nuCheck {
    name = "devbox-picker";
    script = ./devbox-picker.nu;
    arguments = [
      ../../features/taskwarrior/devbox/provider.nu
      (import ../../features/taskwarrior/devbox {
        inherit lib pkgs;
        center = true;
      })
    ];
    inputs = [ pkgs.task-board ];
  };

  conflict-inspection = nuCheck {
    name = "conflict-inspection";
    script = ./conflict-inspection.nu;
    arguments = [ ../../modules/home/programs/llm/skills/resolve-merge-conflicts/scripts/conflicts.nu ];
    inputs = [ pkgs.git ];
  };

  review-checkpoint = nuCheck {
    name = "review-checkpoint";
    script = ./review-checkpoint.nu;
    sources = [ ../lib/process.nu ];
    arguments = [ ../../features/git/review-checkpoint.nu ];
    inputs = [ pkgs.git ];
  };

  slack-guard = import ./slack-guard.nix { inherit pkgs; };

  pr-workflow = import ./pr-workflow.nix { inherit pkgs nuFunctions; };

  pr-review = nuCheck {
    name = "pr-review-test";
    script = ./pr-review.nu;
    arguments = [ pkgs.pr-review.src ];
    inputs = [
      pkgs.git
      pkgs.jq
      pkgs.graphviz
      pkgs.terminal-ui
    ];
  };

  gh-dash-pr = nuCheck {
    name = "gh-dash-pr-test";
    script = ../lib/command-contracts.nu;
    sources = [ ../lib/process.nu ];
    arguments = [ "gh-dash" ];
    inputs = [ pkgs.sysinit-gh-dash ];
  };

  gh-pr-state = nuCheck {
    name = "gh-pr-state-test";
    script = ./gh-pr-state.nu;
    sources = [ ../lib/process.nu ];
    arguments = [ ../../features/github/gh-pr-state.nu ];
  };

  changes-integration = import ./changes-integration.nix { inherit pkgs; };
}
