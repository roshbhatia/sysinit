---
name: local-workflows
description: Find captured threads, review or hand off agent conversations, present a plan or diff for review in a pane, follow PR state, inspect checkpoint patches, plan a remote shell or Rex session, and route durable tasks.
---

# Local workflows

A task, checkout, execution attempt, and terminal are separate identities.
Reuse the selected checkout. A bounded delegate returns evidence to its
coordinator without taking over the task or creating a duplicate task.

| Need | Owning command or skill |
| --- | --- |
| Durable work and acceptance evidence | `taskwarrior` |
| Sesh and worktree lifecycle | `sy`; load `workspace-manage` |
| Explicit queued attempt | `task-queue`; read Taskwarrior's queue reference |
| Owner-requested visible pane operation | `rex`; load the `rex` skill |
| PR head, CI, and unresolved conversations | `gh-pr-state URL`; to follow closure or merge, use `gh-pr-state watch URL --until closed` |
| Present a finished plan or diff for review in a pane | `leaf-pane`; read the execution and terminal reference |
| Select a PR for review in Rex | The PR picker in `generative-tui` |
| Gather review evidence from a PR URL or checkout | `pr-review TARGET --json`; load `pr-walkthrough` for findings and orientation |
| Changes since a review checkpoint | `review-checkpoint diff`; pipe to `hunk patch` for an interactive patch reader |
| Open a normal remote shell | `ssh HOST` |
| Inspect a remote Rex session | `rex -S HOST ls --json`; load the `rex` skill |
| See which agents are running, or go to one | `agents status --json`, then `agents attach SESSION`; Rex owns the sessions and their status |
| Find or review an agent conversation | `agents status --saved --repo . --json`, then `agents review SESSION --json` |
| Continue on another host or harness | `agents handoff SESSION --to HOST --harness HARNESS --preview --json`; read the execution and terminal reference for apply |
| Prior shell command recovery | Atuin history search |

Run a one-off command or short pipeline directly. For code mode, use `scaffold-author` to compose tools in TypeScript when one result determines the next call or the recipe will be reused. Run the workflow on the control-plane host. Use `scaffold-operate` when a run already exists or a step needs recovery. Ere owns the sandbox, and `agents` opens the native conversation.

Use the current harness for one-off authorized delegation. Use `agents board` to see tasks and linked attempts, or `agents threads` to browse captured conversations. Use `agents threads search QUERY` to find a transcript by content and `agents resume SESSION` to reopen a managed session.

If two tools would retry the same step, explain the duplicate execution risk and keep retry with the existing run owner. If a remote runner lacks the files a check needs, explain what its result would omit and use the checkout that has them. A routine local check needs no routing commentary.

Read [verify a session on a runner](references/verify-session.md) to run a check in Ere against the revision reported by `agents review`. For an explicitly queued task-linked run, use `task-queue submit --task UUID --cwd CHECKOUT -- scaffold start WORKFLOW` so the queue observes completion. With `--detach`, the queue observes submission.

Keep short work in the current session. Native helpers or separate queued
harnesses require the current task's delegation authorization; selecting a
mechanism does not grant it. Use separate Git worktrees for concurrent
writers and verify integrated results.

Queue a command for durable PR observation. Use an agent when its independent
judgment or execution adds something to the result.

When GitHub confirms a PR in the active task has just merged, run a
`progress` check-in before closing the task or moving to the next PR. Name
what landed, what is verified, and the next remaining action. Include a
short `pr-walkthrough` of the change if this head has not been covered.
For a stack, account for each merged PR and the work that still depends on it.

For harness-specific work, verify the current session's tools and
permissions. Use a native helper for authorized independent reading when
that keeps unrelated context out of the main session. Use a direct
command for deterministic checks or observations. A fresh context still
shares the checkout unless a separate worktree is created for it.

Read [review and PR details](references/pull-requests.md) for PR queries,
watch outcomes, and review surfaces. Read the
[remote access route](references/execution-and-terminals.md#remote-access)
before connecting.

Read [execution and terminal details](references/execution-and-terminals.md)
only for queue composition, cross-harness execution, session recovery, visible
terminal work, or shared Codex service diagnosis. It owns command contracts,
context handoff, and terminal boundaries. Do not restart a shared service merely
to resolve uncertainty; preserve active sessions and inspect evidence first.
