---
name: browse
description: Use Browse to read or operate web pages in Firefox, including logged-in sites, forms, and tasks that need a human handoff.
---

# Browse

Use the Browse MCP server for the shared Firefox profile. Use the Nix-managed
`browse` CLI when the MCP server is unavailable.

- Open a background tab for the task. Use an existing tab only when the user
  identifies or lends it. If several browsers are connected, select Firefox
  when opening the tab.
- With `execute`, start with `await page.goto(url)` or pass a tab ID the user
  provided. Use `snapshot()` to inspect unfamiliar controls and `ref("e12")`
  or an accessible locator to act. Pass the returned tab ID to follow-up
  calls. Keep dependent actions in one call when they share transient UI.
- Read the result that answers the request, such as a page heading or a
  save confirmation. Close the tabs you opened unless the user needs them.
  Use `handoff(message)` when the user needs to sign in, approve, or complete
  a challenge.

## Connection

If Browse reports a connection problem, use `status` or `browse status`.
`browse firefox` starts the regular profile if Firefox is closed. Ask before
`browse firefox --relaunch` because it closes private windows. For isolated
work, use `browse firefox --dedicated`.

The CLI can open a named tab with `browse tabs --action new --id <id> --url <url>`,
inspect it with `browse snapshot --tab <id>`, and close it with
`browse tabs --action close --tab <id>`.
