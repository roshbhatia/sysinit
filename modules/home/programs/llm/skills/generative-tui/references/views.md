# View examples

Use the existing skill to prepare the content before opening a view. Keep
state in the spec and omit actions when the user only needs to read it.

| Workflow | Terminal view |
| --- | --- |
| PR walkthrough | Show an ordered list of changed entry points and a scrollable explanation for the current section. Bind the list's selection to state and show the corresponding content. |
| Progress | Show verified status by component and the next milestone. Use a table when several steps can proceed independently. Use a meter only for measured counts. |
| Local design review | Show a comparison table with the tradeoffs and an explicit choice when the user asks for a decision in the terminal. Return a known option ID to the skill that owns the decision. |

For a single long section, use a `ScrollArea` containing `Markdown`. For a
compact status view, use a `Stack` containing `Text` and `Table`. Every
element has a `children` array, including leaves. Use `$state` to read from
the spec's state and `$bindState` where a control updates it.

The picker produced by `terminal-ui picker` is also a working example of
state binding, filtering, and returning the selected ID. Set the view
title to the task, PR, or decision the user will recognize in the pane.
