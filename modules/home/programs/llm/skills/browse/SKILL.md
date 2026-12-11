---
name: browse
description: Use Browse to read or operate web pages in Firefox, including logged-in sites, forms, and tasks that need a human handoff.
---

# Browse

Use the Browse MCP server or the Nix-managed `browse` CLI. Check
`browse status --json` for connected browser IDs and profile paths.

- For routine tasks, use the dedicated Browse profile. If it is disconnected,
  start it with `browse firefox --headless`. For a task where the user needs
  to see or interact with the page, use `browse firefox --dedicated`.
- Use the everyday profile when the user requests its tabs or signed-in
  session. A dedicated profile has its own cookies. Pass the chosen browser
  ID when opening a tab, especially when both profiles are connected.

- Open a background tab for the task. Use an existing tab only when the user
  identifies or lends it.
- With `execute`, start with `await page.goto(url)` or pass a tab ID the user
  provided. Use `snapshot()` to inspect unfamiliar controls and `ref("e12")`
  or an accessible locator to act. Pass the returned tab ID to follow-up
  calls. Keep dependent actions in one call when they share transient UI.
- Read the result that answers the request, such as a page heading or a
  save confirmation. Close the tabs you opened unless the user needs them.
  Use `handoff(message)` when the user needs to sign in, approve, or complete
  a challenge.

## Connection

If you started a headless session, run `browse disconnect <browser-id>`
when finished. This quits that Firefox process. Leave a visible handoff
open for the user.

For the everyday profile, use `browse firefox --profile <name>`. Ask before
adding `--relaunch` to restart an open Firefox because private windows close.
If you connected it for one task, disconnect its browser ID when finished.
Firefox can continue reporting automation until the user quits and reopens
it normally.

The CLI can open a named tab with `browse tabs --action new --id <id> --url <url>`,
inspect it with `browse snapshot --tab <id>`, and close it with
`browse tabs --action close --tab <id>`.
