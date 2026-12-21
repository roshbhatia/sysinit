# Execution and terminal reference

Keep task UUIDs and selected checkouts explicit across existing commands. A task,
workspace, execution attempt, and terminal pane describe different things.

## Choose the execution role

First identify the current harness's actual tools and the assignment's scope.
A bounded delegate carries out its assigned work and returns evidence to its
coordinator. It does not take over the parent task, mark that task complete, or
start a new orchestration tree unless its assignment covers that responsibility.

A coordinator owns integration and verification. Choose the execution mode per
task; mode selection does not override delegation restrictions or expand scope.
Continue directly when a helper would add no useful independence or capability.

| Mode | Choose it when | Mechanism |
| --- | --- | --- |
| Native coordination | Bounded research, implementation, or review fits the current harness's helper tools | Native helpers and the roles actually available in this session |
| Cross-harness coordination | Work needs another harness's tools or authentication, an independent process, or a durable queued run | Published harness registry and an explicit `task-queue` attempt |

For native coordination, use the current harness's helper API. Names and
capabilities differ between harnesses; check the available tools rather than
assuming a particular agent type. A native helper does not require another CLI,
Pueue job, workspace, or terminal pane merely to exist.

For cross-harness coordination, use `agents list --details` for the
installed command and context file. Verify its noninteractive flags with installed
help. Pass the task UUID, exact authorization, relevant instructions, selected
checkout, bounded ownership, expected result, and acceptance criteria explicitly.
Read `task-manage` for submission and review. The ACP capability is a transport
capability; it does not establish native helper support or delegation permission.
Selecting a Goose ACP provider alone does not create a multi-harness workflow.

Native helpers can refer to their coordinator's task UUID without creating another
task. Separately queued concurrent units need distinct agreed task UUIDs, linked
back to the coordinator through annotations. Do not submit simultaneous attempts
for the same UUID; `task-queue` rejects them. Read `task-manage` for retry semantics.

For either mode, give read-only helpers access to the selected checkout; isolate
concurrent writers in separate Git worktrees.
Collect each result and verify the integrated outcome before completing the task.
If the checkout already contains a Conductor workflow and this host enables it,
load `workflow-run-conductor` to run it.

## Recover prior command and session context

Start with `agents status --saved --repo . --json`. It lists the agents
running in Rex on this machine and its hosts, with the status each reports,
and the conversations captured on this machine. Each reference names an owning
location and a harness. Related conversations can share a checkout.
Use `agents review REF --json` before acting. Cite recorded turn changes and
recorded test outcomes separately from the current checkout. A source failure
or missing test result should appear as unavailable.

Use `agents attach REF` to show a running agent's pane in the Rex app and
`agents resume REF` when the user asks to restart a saved conversation. Start
a harness in its own tab or session with `agents new HARNESS`, adding
`--host HOST` for another Rex host and `--detach` to leave the app where it is. To move work, preview it with
`agents handoff REF --to HOST --harness HARNESS --preview --json`. Check
the visible messages, repository, destination, and transfer mode against
the assignment. Apply the agreed transfer with `--apply --expect DIGEST`.
Keep the receipt's destination reference or brief path with the task.

Use `agents cloud HARNESS --session ID` for a known hosted session. Run
`agents cloud HARNESS --environment ID --prompt TEXT --preview` to inspect
a proposed hosted submission. The selected environment owns its checkout.
Use the task's delegation and data-sharing scope before submitting a prompt
or enabling remote control. `agents control codex pair` requests a pairing
code from the host daemon. On a machine with local-only repositories, start or
pair requires explicit authorization for host-wide control. Pass
`--allow-host-control` from a permitted personal checkout when authorized.
`agents control codex stop` affects connections to the daemon.

Atuin keeps shell history and captured agent Threads local to this machine;
automatic sync is disabled. Use the Atuin MCP history/thread search tools for
prior commands and conversations, or `atuin threads list --style json`,
`atuin threads search --help`, and `atuin threads show <id>` from the shell.
Threads capture full tool inputs and outputs for the harnesses Atuin supports.
Native harness transcripts remain the source when capture has no matching entry.

`atuin resume` selects a session to resume or continue in another supported
harness. Inspect `atuin resume --help` and use `--print` to review the command
before launching it. A resume does not grant new authorization or replace the
Taskwarrior UUID, selected checkout, queue attempt, or terminal owner. Keep
current work here unless a separate execution is useful and authorized.
Nix owns Atuin settings and its daemon; change sysinit source rather than running
`atuin config enable`, `atuin mcp install`, or native daemon autostart setup.

## Choose the owning command

| Need | Entry point | Owns |
| --- | --- | --- |
| Durable work and acceptance criteria | `taskwarrior`; read the `task-manage` skill | Task UUID, dependencies, annotations, verified completion |
| Sesh and worktree lifecycle | `sy`; read `workspace-manage` | Sesh membership and the lifecycle of Seshy-owned worktrees |
| Local session and pane API | `rex`; read the `rex` skill | Rex sessions, tabs, and panes |
| Explicit queued execution | `task-queue`; read the submission section of `taskwarrior` | Attempt UUID, exact argv/cwd, Taskwarrior linkage and review state |
| Queue scheduling and output inspection | Pueue underneath `task-queue` | Job ID, scheduling, process output and exit status |
| Attachable queued terminal | `task-queue submit --terminal` | One Rex tab per attempt |
| Visible execution requested by the owner | `rex run` | A pane or tab running the exact command |

This guidance does not grant permission to open panes or bypass a tool policy.
Keep short commands inline. Use a queued attempt when separate execution is useful;
do not turn every command into a task, attempt, or pane.

`rex ls --json` lists sessions and `rex block ls --json` lists panes. Read
the `rex` skill before using pane or session actions. Task-linked execution
remains with `task-queue`; use `rex run` when the owner requests a
long-running visible command beside the current pane.

## Compose a task and workspace

1. Inspect the relevant Taskwarrior UUID, ownership, dependencies, and prior attempts.
2. Reuse the selected checkout. `sy current --path --quiet` looks up its sesh;
   a checkout outside Seshy can still be used directly. Do not create a worktree
   merely to run a command. Read `workspace-manage` before changing worktrees
   or registering an app-owned checkout by reference.
3. Choose an exact execution directory inside one repository.
4. Continue current-session work here, or submit one bounded execution through
   `task-queue`. Carry the same UUID, authorized scope, checkout, and acceptance
   criteria. A queue, session, or terminal does not add authorization.
5. Inspect the attempt's output and verify its result. Record completion through
   Taskwarrior or the imported task's owning workflow. Exit zero is not acceptance.

Use the submission examples and prompt contract in `taskwarrior`. Goose, Claude,
Codex, and other installed harnesses use the same
boundary with their own argv. Detached dashboard/MCP launches do not signal queued
completion.

## Inspect and control the right execution

Start with `task-queue status`. Keep the Taskwarrior UUID, attempt UUID, and Pueue
job ID distinct. The `taskwarrior` skill documents submission, inspection,
cancellation, and retry through `task-queue`; Pueue supplies scheduling and output
underneath it. Native helper
results stay with their coordinator unless an explicit queued attempt is needed.

`--terminal` puts the attempt in its own Rex tab. Open a specific attempt
with `task-queue attach <attempt-uuid>` or `task-queue browse`. The pane stays open after the command exits until
Enter is pressed. Closing that pane and ending the queued process are different
actions; inspect the attempt state afterwards.

## Rex and visible panes

Use `rex run -b "$REX_BLOCK" --split right -c DIR -- COMMAND` for a long
visible command when the owner requests that workflow. It requires the caller
to be inside Rex; a desktop agent should use its normal execution tool or
`task-queue` rather than creating a pane to satisfy that condition. Add
`--wait` for the command's exit status. Inspect the result, not the pane's
existence, before claiming completion. Do not replace `task-queue` with a pane
when task-linked execution and review records are required.

Load the `rex` skill for pane discovery, captured output, explicit
command launch, and layout controls. A Rex server can have panes without an
attached app; check `rex client ls` when the user wants a visible pane.

`REX_BLOCK` identifies the pane the harness runs in. Save block IDs for later
steps; labels can change or repeat. Pass argv after `--` when running a
program. Use `rex send` only for text meant for an existing interactive
program, and follow it with `rex send-key enter` only when the user requests
submission. A returned block ID confirms creation; the pane can close as soon
as its program exits.

These commands present a plan or diff for review and accept `--pane BLOCK`,
defaulting to `REX_BLOCK`. Run them in a pane on the host that has the
checkout:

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

## Remote access

Use `ssh HOST` for a remote shell when the user requests the connection.
Rex reaches a configured host's own server with `rex -S HOST`: inspect its
sessions with `rex -S HOST ls --json` before acting, and load the `rex` skill
for pane operations there.

## Agent shells

Invoke Bash explicitly for Bash syntax. Detected Claude/Codex noninteractive zsh
sessions enable unquoted field splitting and literal leading `=` arguments.
Other harnesses can opt in with `SYSINIT_AGENT_SHELL=1 zsh -c '...'`. Interactive
zsh retains its normal rules. These options do not make zsh a Bash interpreter;
quote paths and arguments normally.

## Shared Codex server

Nix runs the local Codex app-server as a user service. Interactive `codex` clients
reuse it; `codex agents` inspects its chats and `codex app-server daemon version`
checks the connection. The desktop app retains its own process lifecycle.
Keep Taskwarrior/Pueue submissions on the existing bounded `codex exec` workflow.
Service restarts can interrupt shared turns. Nix and the platform service manager
own this server; native daemon bootstrap/update commands manage a separate package
installation and do not replace that ownership.

On NixOS and nix-darwin, Nix-owned Codex lifecycle hooks come from
`/etc/codex/hooks.json` and are trusted by native system policy. Plugin and project
hooks retain their own review flow. Hook commands resolve through the stable user
profile; source changes belong in sysinit rather than the generated hook file.
