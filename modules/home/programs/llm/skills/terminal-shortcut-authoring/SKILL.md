---
name: terminal-shortcut-authoring
description: Add or review a managed ty shortcut or shortcut provider. Use when asked to register a repeatable terminal action, expose it in the WezTerm command palette, or assess what permission it needs.
---

# Author ty shortcuts

Run `ty shortcuts` to check the existing catalog. Load `terminal-wezterm`
for pane targeting and local review commands.

1. Identify the installed tool that owns the action. Check its supported
   arguments, working directory, target pane, and side effects. Authorization
   to register a shortcut covers the configuration change. Running the
   underlying command requires the same authorization as a direct invocation.
   Use a disposable checkout and pane to test actions that change state.
2. Add the shortcut to the owning feature's provider catalog.
   `features/review/shortcuts.json` is the review provider catalog.
   Register additional catalogs through `shortcutProviders` in
   `features/wezterm/ty.nix`. Each entry has a unique `provider` and `name`
   pair, a short `title`, and a `command` argument list beginning with an
   executable. Caller arguments follow that list unchanged. Keep credentials
   out of the catalog and keep shell parsing in the owning tool.
3. Provide `paneFlag` for a review command that accepts the GUI's origin
   pane and working directory. Use `pathPrompt` if it needs a file. The GUI
   also passes `--fullscreen` when appropriate. CLI-only shortcuts omit
   `paneFlag`.
4. Build `ty`, verify discovery and argument forwarding through
   `ty shortcut <provider> <name>`, and exercise the real action. For a palette
   entry, check the originating pane and working directory. Check cancellation
   if it prompts for a path. Follow the repository checks before publishing it.
