---
name: generative-tui
description: Present task data in an interactive Rex view, such as a filterable PR picker, a walkthrough by section, or a progress dashboard. Use when the user requests a terminal view or a choice in Rex.
---

# Generative terminal UI

Gather facts using the workflow that owns the data. Use `terminal-ui catalog`
for the live component and action schema, then write a JSON spec in a private
temporary directory. Put existing facts in `state` and bind components to them.
For a filterable list, save `[{value, label}]` as JSON and run
`terminal-ui picker "Title" items.json` to produce the spec.

Resolve the destination pane using the `terminal-rex` skill; it defaults to
`REX_BLOCK`. Run
`terminal-ui-present --pane BLOCK --cwd DIRECTORY -- /absolute/path/to/spec.json`.
The launcher validates the spec and returns a JSON record with the new
`pane_id` and a `result` file path. Pass `--wait 2min` before `--` to also
receive `outcome` when the pane closes. An exit result is data. Check it against
the original choices and use the owning workflow for any subsequent action.
Ctrl+C closes the view without a selection.

The `terminal-ui` MCP server targets the newest running view on the same host.
Use `snapshot` to verify the title and the visible controls before using
`act` to focus controls or type into a filter. A user selects or submits
from the pane. Keep generated views free of passwords and other secrets
because the MCP snapshot includes rendered screen text.

For a PR review picker, run the bundled
`scripts/pr-picker.nu` with Nix-pinned `nu --no-config-file` from the repository
being reviewed. It queries open PRs, shows the check and review state, validates
the selected number, and opens it with Leaf. For progress and walkthrough
layouts, read [View examples](references/views.md).
