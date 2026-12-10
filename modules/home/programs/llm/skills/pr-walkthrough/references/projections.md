# Choosing a PR projection

Draw the relationship that changed. Name the entities and read each arrow as a
sentence. Use enough surrounding context to show what now reaches what. A graph
earns its space when following those connections explains the PR.

| Graph | Nodes | Meaning of an arrow | When to use it |
| --- | --- | --- | --- |
| Call graph | Functions or methods | Calls or dispatches to | A caller gains a fallback, bypasses a check, or reaches a different implementation. Use calldiff for supported languages and verify conditional or dynamic calls in source. |
| Feature or semantic graph | User controls, domain concepts, rules, implementations, tests | Enables, supplies, implements, verifies | A feature crosses layers and its user-facing name differs from the symbol implementing it. Name each relationship. |
| Data flow | Field, transformation, store, consumer | Reads, derives, writes, emits | A value changes meaning or destination. Label the field and follow it across its actual boundaries. |
| Dependency or execution graph | Jobs, packages, services, build targets | Requires, triggers, gates | A prerequisite changes, a job splits, or several paths converge. For Actions use the GitHub Next CI comparison; keep the downstream gate visible. |
| State or event graph | States, events, actors | Transitions on, sends, retries | A change introduces a retry loop, terminal state, or handoff. Label the condition that takes the edge. |

Use implementation names for nodes. Give different entities distinct labels,
qualifying a name with its module when needed. Mark edges introduced at the head
as added and edges that existed only at the base as removed. Include common
edges when they explain a fork or join. Link changed relationships to the patch.
When a relationship is uncertain, inspect the implementation before drawing it.
For a graph with several paths, add `visual.nodes` keyed by symbol. Each card
has a `detail` stating what the caller reads, returns, or waits for. Mark a
new or deleted symbol with `status`. Use the same name on the card and in the
diff. “Returns a matching alpha” tells the reviewer what to check. “Improves
version resolution” leaves that work to the reader.

For actions/setup-node#1674, the action input `allow-alpha` supplies
`nodeInfo.allowAlpha`. In `OfficialBuilds.evaluateVersions`, an opt-in after a
stable miss reaches `findAlphaVersion`. The error-hint path also calls that
helper when opt-in is off. These are two callers with different effects.
Keep the stable/default/opt-in outcomes in prose. For actions/setup-node#1631
the existing CI step changes a pinned version. The old/new pin and a hunk link
explain the patch.

Keep measurements, screenshots, contracts, and reading orders in their native
form. Reach for an image when there is a meaningful graph to draw. The CLI
accepts directed edges from the reviewer or agent and renders SVG and PNG.
The CI projection extracts actual jobs and dependencies from both revisions.
