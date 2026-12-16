---
name: ere-runner
description: Choose and use a configured coding-agent runner when work needs an existing remote session, a persistent isolated workspace, or runner-specific tools. Also covers native runner evals and opening sessions with ty.
---

# Ere runners

## When to use a runner

Choose from the task's needs. A user can ask to continue work in a saved
remote session, use an isolated workspace that survives disconnects, or
check behavior in a configured runner's Linux environment without knowing
the runner tool's name.

- Resume a tracked session on its owning runner. Keep its workspace and
  session identity.
- Use a configured runner when the work needs its persistent sandbox,
  dependencies, or execution environment. For a deterministic command in
  an existing sandbox, use `ere exec`. Start a new agent session when the
  requested work calls for one.
- Keep ordinary edits, reviews, and quick checks in the current checkout.
  Use the existing queue workflow for durable work that only needs scheduling.
- Apply this selection quietly. Mention the runner when its placement affects
  the result, the user needs a session to resume, or access blocks the work.
  Selecting a runner grants no additional authority to delegate, queue work,
  or interrupt an existing session.

## Commands

When the request is to review an existing conversation, start with
`agents sessions --host HOST --json` and `agents review REF --json`. Use the
provider and host in the reference to identify its execution owner. Inspect
a transfer with `agents handoff REF --to HOST --harness HARNESS --preview`.

Run Ere from the controller. A host selects the deployment, a runner alias selects
a sandbox, and a session ID selects a conversation. Use the native Ere commands
to preserve that relationship.

| Need | Command |
| --- | --- |
| Discover Arrakis runners | `ere --host arrakis ls` |
| Inspect runtime readiness | `ere --host arrakis doctor codex` |
| Open a new native session | `ere --host arrakis start codex` |
| Resume a tracked session | `ere --host arrakis threads`, then `ere --host arrakis continue SESSION_ID` |
| Check native skills and session lifecycle without inference | `ere --host arrakis eval opencode --skill code-search,code-validate-change` |

Use the existing runner alias or the picker from `ere --host arrakis start`.
Keep the host selector when continuing a session. The deployment owns the
backends, workspace, and saved state. Login uses the runner's native prompt.

For a requested visible terminal, load `terminal-wezterm` and use
`ty shortcut ere arrakis PANE_ADDRESS` to open the runner picker beside that
pane. For a specific runner or session, use
`ty pane run PANE_ADDRESS -- ere --host arrakis start codex` or pass the native
`continue` command. Run status checks and evals directly unless the user asks
for a visible pane.

A timeout leaves the session state uncertain. Inspect the tracked session before
release, and use `ere --host arrakis plan` before a requested deployment change.
For a normal remote shell or a WezTerm mux attach, use `workflow-route-local`.

## Namespace Devbox

Use `ere devbox list` to inspect boxes and `ere devbox list BOX` to inspect the sessions on a running box. In WezTerm, open **Namespace: browse terminals**. The picker reads recent targets locally and queries the Namespace inventory. With nsc available, it shows which boxes are running or stopped. **Browse Namespace terminals** opens the provider's interactive picker.

- Attach to an existing terminal with `ere devbox attach BOX SESSION`. An explicit selection records the box and session for later use.
- Resume a saved conversation on its owning box with `ere devbox resume BOX codex THREAD` or `ere devbox resume BOX claude THREAD`. Ere reattaches to the running tmux session. After a VM stop, Resume starts the exact thread again from disk. Both the harness and the saved thread must exist on that box.
- For unattended commands, run `devbox exec -d BOX -- COMMAND` and retain the returned execution ID for `devbox logs BOX EXEC_ID`. Closing the local client leaves that command running. A Devbox stop ends processes. For unattended work launched inside an interactive session, pair `boxctl task mark NAME` with `boxctl task clear-mark NAME` on completion. An unclosed marker keeps the box billable.

Use `devbox login` when the Namespace CLI requests authentication.
