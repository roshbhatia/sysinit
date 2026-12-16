# Pass a commit check between Orc and Scaffold

Orc owns the local harness session, stage graph, review gates and artifacts. Scaffold can take a published value and run a separate Temporal workflow that survives a worker restart. If the check belongs to an existing Orc stage and its provider can run it, keep that check in Orc.

This example uses the provider-neutral Orc CLI, Scaffold, Git and jq. Run the blocks in the same Bash shell from a Git checkout with at least one commit.

### Publish the input in Orc

An Orc `Artifact` holds the JSON input to Scaffold’s bundled `check-commit` workflow. The `example` repository alias is the binding that `scaffold start --repo` supplies. This example explicitly scopes Orc to the checkout.

```bash
set -euo pipefail
repo=$(git rev-parse --show-toplevel)
revision=$(git -C "$repo" rev-parse HEAD)
input_name="check-input-$revision"

jq -n --arg name "$input_name" --arg revision "$revision" '{
  apiVersion: "orc.dev/v1alpha1", kind: "Artifact", metadata: {name: $name},
  spec: {mediaType: "application/json", content: {repo: "example", revision: $revision}}
}' | orc apply --scope "$repo" --no-reconcile -f -
```

### Submit once and save the receipt

```bash
receipt=$(mktemp)
orc get artifact "$input_name" --scope "$repo" --raw |
  scaffold start check-commit --repo "$repo" --input - --detach > "$receipt"
id=$(jq -er .workflowId "$receipt")
run=$(jq -er .runId "$receipt")
printf 'Scaffold receipt: %s\n' "$receipt"
```

`--raw` emits the artifact body. `--detach` returns the IDs as soon as Temporal accepts the run. A second submission creates another run. After an interruption, reuse the saved IDs with `scaffold result` or `scaffold tui`. If the receipt was lost, inspect `scaffold list` before resubmitting.

### Return the successful result to Orc

```bash
result=$(scaffold result "$id" --run "$run")
output_name="check-result-$id"
jq -en --arg name "$output_name" --arg id "$id" --arg run "$run" \
  --arg revision "$revision" --argjson result "$result" '{
    apiVersion: "orc.dev/v1alpha1", kind: "Artifact", metadata: {name: $name},
    spec: {mediaType: "application/json", content: {
      workflowId: $id, runId: $run, revision: $revision, exitCode: $result.exitCode
    }}
  }' | orc apply --scope "$repo" --no-reconcile -f -
orc get artifact "$output_name" --scope "$repo" --raw
```

The foreground `result` command waits for this exact execution. The shell stops before publishing if the workflow fails. Repeating the result block with the same inputs addresses the same Orc artifact. Full command logs stay on the Scaffold worker. Orc can consume the named artifact through an `artifactRef` in a subsequent execution.

This is a one-shot handoff. Orc event delivery is at least once, and `scaffold start --detach` allocates a new workflow ID on each call. An automatic event bridge would need to map Orc’s operation ID to a stable Temporal workflow ID and recover the original receipt on redelivery. Each graph’s owner handles its own cancellation and approvals.
