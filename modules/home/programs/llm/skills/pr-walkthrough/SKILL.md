---
name: pr-walkthrough
description: Review or walk through a pull request using changed entry points, ownership boundaries, and data flow. Lead with findings for a review and with the reading order for a walkthrough.
---

# PR walkthrough

1. Run `pr-review TARGET --json` with a PR URL, number, or checkout path for
   the evidence and exact base and head. Choose the review question and evidence using
   [Choosing a PR projection](references/projections.md). Use the matching checkout, then load
   `review-change-groups` and read the changed code, callers, and downstream
   owners. Use `review-call-graph` when call edges matter.
2. Explain the affected behavior, the entry point, who owns state and decisions,
   and where the flow ends. When a graph helps, label calls, decisions that
   govern execution, and data dependencies. Use a small slice around the
   change. Include the smallest reading order that helps a
   reviewer understand the change. Tie important claims to the inspected head
   and focus on verification points. Use existing review comments as context.
   For a review, lead with actionable findings and file references, then include
   the orientation in the same result. For a walkthrough, lead with the reading order.
3. Return one review or walkthrough. For a terminal view, write a private
   JSON file with the reviewed `head` and a `breakdown` containing a
   `summary` and optional `findings` and `steps` arrays of `{title, body}`.
   Describe the behavior and where to verify it. Use steps to give the
   reader a short reading order with file or symbol names. Include the
   concrete issue and its effect in each finding. Put the same content
   in the breakdown when using `generative-tui` for an optional custom
   `view`. The CLI supplies fresh evidence under `state.review` and opens
   the full breakdown in the terminal pager on Enter. Run
   `pr-review URL --context FILE` or
   `ty shortcut review pr -- URL --context FILE` for a dedicated terminal tab. Verify the
   view and keep its artifacts outside publishing flows.
4. Finish with a brief `progress` check-in covering what was reviewed, remaining
   verification, and the next action if one remains. Reuse the same check-in
   when the review is part of reporting a verified merge.

<!-- include: local-planning.md -->

Adapted from [Warp's PR walkthrough](https://github.com/warpdotdev/common-skills/blob/8792394ff1b655e0af451b8fabb68ef0cfcbd208/.agents/skills/pr-walkthrough/SKILL.md).

For a graph, put inspected relationships in `breakdown.visual.edges`. Give each
edge a `from`, `relation`, and `to`. Set `status` to `added` or `removed` for
changes and attach the changed `file` and optional right-side diff `line`. Use
`--projection ci` for workflow job topology. Keep outcome comparisons, metrics,
and goal or impact in the walkthrough text. Run `pr-review URL --context FILE
--artifacts` to inspect the image and its hunk links. For a shared terminal
demonstration, open the graph in a dedicated tab with `ty shortcut review pr`.
Enter moves into the walkthrough, g returns to the graph, and evidence opens
in a terminal diff viewer in that same tab. Use b when the reviewer wants the
interactive browser projection. On macOS it opens in Leaf Browser.
