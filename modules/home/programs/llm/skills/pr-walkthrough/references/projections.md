# Choosing a PR projection

Write the question a reviewer needs to answer and identify the evidence at the
base and head. Choose the smallest representation that exposes the difference.
The question comes from the changed behavior. A filename, language, or
available renderer alone is insufficient.

| Review question | Projection | Evidence and when to skip |
| --- | --- | --- |
| Given the same input, who gets a different outcome? | Before/after decision table. Use a decision tree only when the order of choices matters. | Hold the input constant across revisions. Link the resolver and a boundary test. A single changed constant often needs just the diff. |
| Can this operation be retried, reordered, or left half complete? | Sequence or state transition diagram showing the changed edge and its owner. | Trace the writer, commit point, retry and terminal state in the implementation. A straight-line helper extraction usually needs only a reading order. |
| Where did this value come from, and which stored or emitted value changes? | Data lineage map from source through transformation to destination. Label the field or record on each edge. | Follow a representative input through the actual readers and writers. For one local expression, show the expression and an example. |
| Which callers must adapt? | Contract comparison with an old and new example request, response, CLI invocation, event or schema. | Check defaults and the affected consumer. A renamed private variable rarely warrants a contract view. |
| What now depends on what, and what is gated? | Dependency graph limited to the changed edge, its prerequisites and downstream effects. For CI, use a job graph when a gate, trigger or execution path is the subject of review. | Verify the actual dependency or trigger at both revisions. A pinned action version with identical job relationships is clearer in the patch. |
| What will someone see or do differently? | Matched before/after captures of the affected interaction, or a terminal transcript for CLI output. | Hold data, viewport and interaction state constant. Use captures from the implementation. A generated illustration cannot establish what actually rendered. |
| How much did latency, cost, throughput or resource use change? | A small measurement table, or a distribution when spread matters. | Give units, workload and comparable measurements. Put an unmeasured expectation in the impact note and identify the measurement still needed. |
| Can old and new versions coexist during deployment? | Rollout compatibility matrix or migration timeline. | Trace mixed-version reads/writes, cutover and rollback against the migration and callers. Omit this view for an ordinary deploy with no compatibility boundary. |

Count a projection as useful when a reviewer can point to the changed case,
say what consequence follows, and open evidence for it. Keep enough unchanged
context to reveal the difference. Use a second projection only for an
independent review question. For a small, self-explanatory patch, one
sentence with a file or hunk link is a complete walkthrough.

The CLI generates branch diagrams and CI comparisons. Other visual categories
can use an inspected or generated PNG via `visual.image`. A table, transcript
or reading order can live directly in the walkthrough. Label expectations as
expectations and reserve observed claims for inspected code, tests, captures
or measurements.

## Worked examples

- In `actions/setup-node#1674` the review question is which Node version CI
  installs. Compare stable available and alpha-only availability across the
  old resolver, new default, and new opt-in behavior. Link the installer
  hunk and its precedence tests. The workflow added to exercise the input
  supplies verification.
- In `actions/setup-node#1631` one existing step updates its pinned action.
  Show the dependency and old/new version in the patch. The job graph adds
  no information about the pin or its upstream behavior.
