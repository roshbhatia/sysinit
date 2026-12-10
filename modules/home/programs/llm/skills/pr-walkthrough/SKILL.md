---
name: pr-walkthrough
description: Review or walk through a pull request using changed entry points, ownership boundaries, and data flow. Lead with findings for a review and with the reading order for a walkthrough.
---

# PR walkthrough

1. Resolve the exact base and head from Git or PR metadata. Use the matching
   checkout, then load `review-change-groups` and read the changed code plus the
   relevant callers and downstream owners. Use `review-call-graph` for a
   supported language when call edges matter.
2. Explain the affected behavior, the entry point, who owns state and decisions,
   and where the flow ends. When a graph helps, label calls, decisions that
   govern execution, and data dependencies. Use a small slice around the
   change. Include the smallest reading order that helps a
   reviewer understand the change. Tie important claims to the inspected head
   and focus on verification points. Use existing review comments as context.
   For a review, lead with actionable findings and file references, then include
   the orientation in the same result. For a walkthrough, lead with the reading order.
3. Return one review or walkthrough. If an interactive WezTerm view was
   requested, use `generative-tui` to show its sections and verify it offline.
   Keep local artifacts outside tracked files and publishing flows.
4. Finish with a brief `progress` check-in covering what was reviewed, remaining
   verification, and the next action if one remains. Reuse the same check-in
   when the review is part of reporting a verified merge.

<!-- include: local-planning.md -->

Adapted from [Warp's PR walkthrough](https://github.com/warpdotdev/common-skills/blob/8792394ff1b655e0af451b8fabb68ef0cfcbd208/.agents/skills/pr-walkthrough/SKILL.md).
