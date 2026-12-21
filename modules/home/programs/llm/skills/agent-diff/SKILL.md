---
name: agent-diff
description: Open or reuse a Diffview split in Neovim beside the invoking agent. Use when asked to review this agent’s edits, see a local worktree diff, or look at the edits of one agent turn.
---

To open a diff beside this agent in Rex, run `agent-diff` from its
checkout. Pass `--cwd` when the command runs from a different directory.
Use the current session directory, including its worktree, rather than a parent checkout.
The command validates the invoking pane and reuses its live Neovim diff pane.
When the user names a pane or asks to preserve focus, load the `rex` skill for targeting.
Use `--pane-id <block-id>` for an explicit caller; it defaults to `REX_BLOCK` and `--background` to preserve
focus. Both flags can be used together:

```sh
agent-diff --cwd "$checkout" --pane-id "$caller_pane" --background
```

The pane shows Diffview: the uncommitted changes against `HEAD`, or with
`--last-turn` or `--turn ID` the edits of one recorded agent turn, untracked
files included. A hook records each turn and prints a link to it; on macOS
the link is a `file://` URL that Rex opens with a click. The pane opens to
the right of a wide pane, below a tall one, and floats over a small one.

Use `agent-diff --allow-directory --file PATH --line LINE` to show one
file at a line. A changed file opens as its diff and an unchanged file as source.
Use `--base` for explicit Diffview comparisons. Plain directories open in
Neovim's directory view.
To offer a review without opening a split, run `agent-review-link`
with the checkout directory and show the returned `review://` link. Ordinary
file links open the file.
Use `review-change-groups` for durable Changes notes and grouped analysis.
