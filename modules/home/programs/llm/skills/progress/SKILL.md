---
name: progress
description: Show a visual status of the current task or named project. Use when asked what is complete, in progress, blocked, or still to do across components and their integration.
---

# Task progress

Use the task already in the conversation or the supplied task ID. Anchor the view to the agreed outcome. Check the relevant evidence available now, such as a test result, PR head, deployed revision, or linked Taskwarrior record. A progress request is a read-only snapshot. If the user asks during ongoing work, show the snapshot and continue that work.

After a verified PR merge or a completed PR walkthrough or review, use the
same check-in to record the milestone, remaining validation or rollout, and
the next action if work remains.

Draw the smallest diagram that explains what can proceed. Name nodes after the actual components or handoffs. Give independent branches their own rows and join them at their real dependency. Label a required integration or rollout separately when its status differs from the components it connects. For a simple task, a single line is enough.

Use aligned ASCII in a fenced text block by default. Use Mermaid when the surface renders it and a branching graph is easier to follow there. Put the status in words inside each node so the diagram works in monochrome. An arrow means the next item depends on the previous one. In a narrow pane, stack the stages vertically so lines do not wrap. For a large system, show the milestones on one screen and expand the active or blocked branch. Keep the same names, positions, and direction across updates where possible.

Use **Done** for a met acceptance condition, **Active** for work actually underway, and **Next** for agreed work yet to start. Use **Blocked** when a specific obstacle prevents progress and **Unknown** when the evidence is missing. A queued job is waiting, a merged PR can still await rollout, and an untested connection stays unverified. Avoid percentages calculated from counts of unequal components.

For a requested interactive terminal view, use `generative-tui` with the
same status evidence and next milestone. Open it in a separate pane.

For example, if two components have passed their checks and the integration test is running:

```text
Parser   [Done] --+
                  +--> Import test [Active] --> Rollout [Next]
Storage  [Done] --+
```

Below the diagram, give the evidence a reader needs to interpret it and the next observable milestone, usually in one or two sentences. If blocked, name what would unblock it. Include a link or command when it lets the user check a claim. Omit per-node bullets that repeat the diagram.
