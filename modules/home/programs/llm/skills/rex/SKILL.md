---
name: rex
description: Drive the Rex terminal from the CLI. Use to find or read a pane, run a command in a split, tab, or floating pane, arrange layout, present a plan or diff for review with Leaf or Neovim, or act in a remote Rex session.
---

# Rex control

Run `rex __internal skill --feature-session-naming=false` and follow the guide
it prints. The guide comes from the installed Rex CLI, so it describes the
commands available in that version.

If the command fails, the installed Rex version predates the guide. Start with
`rex whoami --json`, then use `rex --help` and `rex COMMAND --help`.

`REX_BLOCK` identifies the pane the harness runs in. The session-start hook
supplies the same value with the session it belongs to. Save block IDs for
later steps; labels can change or repeat.

## Run and review beside a pane

Pass argv after `--` when running a program. Use `rex send` only for text
meant for an existing interactive program, and follow it with
`rex send-key enter` only when the user requests submission.

```sh
rex run -b "$REX_BLOCK" --split right --ratio 45 -c "$PWD" --json -- nvim .
rex run -b "$REX_BLOCK" --split below --wait -- cargo test
rex capture -b "$REX_BLOCK" --trim
rex -S HOST ls --json
```

A returned block ID confirms creation; the pane can close as soon as its
program exits. Use the shell directly for short commands whose output you
need, and `task-queue` for a durable attempt. Reach a configured remote host's
server with `rex -S HOST`, and run review commands in a pane on the host that
has the checkout.

These commands present a plan or diff and accept `--pane BLOCK`, defaulting to
`REX_BLOCK`:

```sh
leaf-pane open -- FILE_OR_URL
leaf-pane plan --wait 10min -- /path/to/plan.md
leaf-pane review --cwd "$PWD" -- --staged
leaf-pane branch
pr-review-pane -- PR_URL
agent-diff --cwd "$PWD" --background
agent-diff --last-turn
```

`leaf-pane plan`, `review`, and `branch` return the path of the local verdict
file, and its content with `--wait`. Load `review-worktree-diff` for
`agent-diff` and `generative-tui` for `terminal-ui-present`.
