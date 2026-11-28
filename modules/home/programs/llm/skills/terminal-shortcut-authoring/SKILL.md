---
name: terminal-shortcut-authoring
description: Register or change ty shortcut definitions and provider catalogs, or assess what registering a shortcut authorizes. Use terminal-wezterm for running an existing shortcut.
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
   executable. Keep credentials out of the catalog and keep shell parsing in
   the owning tool.
3. Set `paneFlag` to the tool's native pane option, or to an empty string for a
   positional pane. The shortcut adapter maps shared invocation context to
   the tool's arguments. Context carries the pane `address`, `cwd`, optional
   `fullscreen`, and optional `path`. Declare `pathPrompt` for shortcuts
   that accept the file operand and `fullscreen: false` for tools without a
   fullscreen option. Set `palette: false` for contextual shortcuts that
   require extra CLI arguments. Omit `paneFlag` for shortcuts without pane
   context.
4. Build `ty`, verify discovery and argument forwarding through
   `ty shortcut <provider> <name>`, and exercise the real action. For a palette
   entry, check the originating pane and working directory. Check cancellation
   if it prompts for a path. Follow the repository checks before publishing it.
