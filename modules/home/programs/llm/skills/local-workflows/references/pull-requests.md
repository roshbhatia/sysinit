# Review and pull request observation

## Choose a review surface

- For the current checkout, use `git diff` or `git diff --cached` for changes
  relative to the index or HEAD. For changes since an existing review
  checkpoint, use `review-checkpoint diff`. The patch can be piped to
  `hunk patch` when the user wants an interactive reader.
- For a live Neovim working-tree split, load `review-worktree-diff` and target the
  current checkout and intended Rex pane.
- For a GitHub PR patch, use `gh pr diff URL`. To read and review a PR
  in a pane, use `leaf-pane pr -- URL`. `gh-pr-diff URL` opens its diff in Diffview;
  in a checkout of its branch, `<leader>dp` in Neovim does the same.

## Observe a pull request

Use `gh-pr-state URL...` for a fresh snapshot. For an open PR it includes the
head, GitHub's review decision, each reviewer's latest opinion and reviewed
commit, unresolved thread links, check rollup, and merge state. If
`reviewers_complete` is false, verify a missing reviewer using the paginated
review history. A review on an earlier commit may still count under branch
protection. Give the reviewed commit when it differs from the current head.

When asked why a PR cannot merge, identify the specific remaining work. Link
the open conversation or requested changes. Inspect `gh pr checks URL --required`
for gating CI. Report conflicts (`DIRTY`), a stale base (`BEHIND`), drafts, or
an outstanding approval when GitHub reports them. For `BLOCKED` or `UNKNOWN`
with no identified reason, say which requirement you could not verify. The
local `ready` flag applies a conservative approval policy.

After submission, `gh-pr-state subscribe URL` registers review, head, state,
conflict, and completed check-suite events. GitHub reuses a matching subscription
and expires it after 24 hours. Keep its ID when handing the PR to another session.
The session that submitted a PR follows it by default. Run the listener as a
background command: it exits on the first event, which returns control to the
session. Start it again after each event and each timeout:

```sh
gh event listen --subscription ID --timeout 30m
```

To print a stream of events in a pane instead, add `--follow`.
Read a snapshot when the listener attaches, on reconnect, and on relevant events.
Events missed while disconnected are lost. Thread resolution alone emits none of
these events. Refresh on a status request and before a merge. Finish the
requested wait when its condition occurs or its deadline expires. Subscription
registration by itself does not wake a closed agent session.

If this GitHub CLI or account cannot receive events, return the snapshot and
the reason. GitHub participation notifications follow the user's notification
settings. Use `gh-pr-state watch URL --until ready --timeout 30min` only when
the user requests a bounded polling fallback. For a merge or closure use
`--until closed`. Exit 8 means the deadline elapsed. A wait that must survive
the session belongs to an explicitly requested queued task.

Before an authorized merge, verify the head, required checks, any named
reviewer's approval, unresolved conversations, and repository policy. Use
`gh pr merge --match-head-commit` on ordinary PRs and the stack workflow on
stacked PRs. Observe the merge and any expected deployment separately.
