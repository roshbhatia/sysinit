---
name: rex
description: Drive the Rex terminal from the CLI. Use to find or read a pane, run a command in a split, tab, or floating pane, arrange layout, or act in a remote Rex session.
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
