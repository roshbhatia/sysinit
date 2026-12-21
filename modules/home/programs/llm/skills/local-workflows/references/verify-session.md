# Verify a session on an Ere runner

Use this when someone asks whether the commit associated with an existing agent session passes a check on a particular runner. The workflow reads the current checkout revision reported by `agents review`, then runs your check in the selected Ere workspace only if its HEAD matches. The runner’s dependencies and working files participate in the check. Uncommitted changes from the session’s checkout do not travel with its commit ID.

On the controller, choose the conversation you intend to verify. Keep its returned `ref` intact.

```sh
agents status --saved --host local --repo . --json | jq '.sessions[] | {ref, title}'
```

Set `skill_dir` to the directory containing this installed skill’s `SKILL.md`. Supply the reference, host, runner and check as JSON. Replace the values below with your selections.

```sh
scaffold start "$skill_dir/references/verify-session.ts" --input - <<'JSON'
{
  "session": "session/local/codex/SESSION_ID",
  "host": "my-host",
  "runner": "my-runner",
  "check": ["npm", "test"]
}
JSON
```

The worker needs `agents` and `ere` on its PATH. The configured runner needs a Git checkout and the check’s dependencies. The workflow starts zero model calls. A revision mismatch or failed check fails the workflow. Read **runner-check** logs for the guest diagnostic. A missing session revision leaves **session-revision** waiting for operator review.

Add `--detach` to receive the run IDs immediately. Open `scaffold tui WORKFLOW_ID` to see both steps. Install Scaffold’s optional `extras#agents-session` on the operator host to make **t** resume the original reference. For an already running terminal, use `agents attach REF`.
