-- The keymap. prune.lua removes the shipped shortcuts this setup does not
-- use; the ones it keeps are bound again at the end of this file.
-- See keymap.lua for what `pass`, `edge`, and `always` do.
local keymap = require("sysinit.keymap")
local program = require("sysinit.program")

local EDITORS = program.EDITORS
local TRACE_KEYS = program.join(EDITORS, { "slk", "traces", "orc", "diffnav" })
local TRACE_NAV = program.join(EDITORS, { "traces", "orc" })
-- An agent harness in the foreground keeps ctrl+w for its prompt. Every
-- other chord stays with Rex; ctrl+g sends them to the harness.
local PROMPTS = program.join(EDITORS, sysinit.harnesses)
-- Programs that scroll their own view with the scroll chords. A harness is
-- listed only when its configuration binds them: at any other prompt ctrl+d
-- ends the program.
local TUI_SCROLL = program.join(
  EDITORS,
  { "opencode", "pi", "traces", "orc", "slk", "diffnav", "changes", "less", "man", "bat" }
)

keymap.map({
  -- Panes
  { "ctrl+s", "pane.split.down" },
  { "ctrl+v", "pane.split.right" },
  -- Zoom on z, as tmux. ctrl+m is Enter to a program that does not ask for
  -- the extended keyboard protocol.
  { "ctrl+z", "pane.zoom" },
  { "ctrl+n", "pane.focus_next", pass = TRACE_KEYS },
  -- An editor keeps ctrl+w for its own windows, and an agent for its prompt.
  -- Rex's own cmd+w also closes the pane, and the tab with its last pane;
  -- cmd+shift+w closes the window and leaves its session running, like a
  -- detach.
  { "ctrl+w", "client.close", pass = PROMPTS },
  -- The floating pane is the terminal that comes and goes, so it is on t,
  -- as the terminal toggle of the editor is. A new tab is cmd+t.
  { "ctrl+t", "sysinit_float_toggle" },
  { "cmd+f", "sysinit_float_toggle" },
  -- Find on the slash, as in Vim.
  { "cmd+/", "client.find.open" },
  { "ctrl+/", "client.find.open", pass = EDITORS },

  -- Back and forward through the panes visited, in any tab or session, as in
  -- a browser. Undo reopens the pane closed last.
  { "cmd+[", "client.navigate.back" },
  { "cmd+]", "client.navigate.forward" },
  { "cmd+shift+z", "session.undo_close" },

  -- Scrollback. A program that scrolls itself keeps the chords; a shell does
  -- not, so ctrl+d no longer ends it. Claude Code, Codex, and Grok read
  -- ctrl+d as exit and scroll a fullscreen transcript with the paging keys
  -- only, so they get those. Grok has no key for either end of its
  -- transcript while its prompt has the focus.
  -- Lock the shortcuts with ctrl+g to send the keys themselves.
  {
    "ctrl+u",
    "client.scroll.lines",
    args = { count = -30 },
    pass = TUI_SCROLL,
    send = { claude = "pageup", codex = "pageup", grok = "pageup" },
  },
  {
    "ctrl+d",
    "client.scroll.lines",
    args = { count = 30 },
    pass = TUI_SCROLL,
    send = { claude = "pagedown", codex = "pagedown", grok = "pagedown" },
  },
  {
    "ctrl+shift+u",
    "client.scroll.top",
    pass = TUI_SCROLL,
    send = { claude = "ctrl+home", codex = "ctrl+home" },
  },
  {
    "ctrl+shift+d",
    "client.scroll.bottom",
    pass = TUI_SCROLL,
    send = { claude = "ctrl+end", codex = "ctrl+end" },
  },
  { "cmd+k", "sysinit_clear" },
  { "cmd+e", "sysinit_edit_scrollback" },

  -- Tabs
  { "ctrl+tab", "client.tab.next", pass = { "opencode" } },
  { "ctrl+shift+tab", "client.tab.previous", pass = { "opencode" } },
  { "cmd+shift+r", "client.tab.rename" },

  -- Windows and sessions
  { "cmd+n", "sysinit_new_window" },
  { "cmd+shift+t", "sysinit_new_session" },
  { "cmd+s", "session.switch" },
  { "cmd+o", "pane.go_to" },
  -- The tabs move between the sidebar on the left and the toolbar below the
  -- panes; home.nix sets that edge.
  { "cmd+b", "client.tab_style.toggle" },
  { "cmd+i", "client.sidebar.activity.toggle" },
  { "cmd+shift+i", "pane.view_activity" },

  -- Palette and config
  { "cmd+r", "client.config.reload" },
  { "ctrl+;", "client.palette.toggle" },
  { "ctrl+shift+p", "client.palette.toggle" },

  -- Clipboard. paste.lua sends a copied image through ssh; anything else
  -- pastes as usual, and paste still works while the shortcuts are locked.
  { "ctrl+shift+c", "pane.copy" },
  { "ctrl+shift+v", "pane.paste" },
  { "cmd+v", "sysinit_paste", always = true },
  -- Hint-based copy: a letter on each URL, path, and hash on the screen.
  -- In copy mode it is f, as the editor jumps by label with f.
  { "cmd+shift+f", "thumbs" },
  -- Copy mode moves with Vim keys; y copies and leaves it, and space leads
  -- to the link actions in copy.lua.
  { "ctrl+escape", "sysinit_copy_mode" },
  { "ctrl+shift+x", "sysinit_copy_mode" },
})

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  keymap.map({
    { "ctrl+" .. key, "pane.focus." .. direction, pass = TRACE_NAV, edge = key },
    {
      "ctrl+shift+" .. key,
      "pane.resize",
      args = { direction = direction, amount = 3 },
      pass = EDITORS,
    },
  })
end

-- cmd or ctrl with a digit goes to a tab of the session; ctrl+shift with a
-- digit goes to a session.
for index = 1, 9 do
  keymap.map({
    { "cmd+" .. index, "sysinit_tab_goto", args = { index = index } },
    { "ctrl+" .. index, "sysinit_tab_goto", args = { index = index } },
    { "ctrl+shift+" .. index, "sysinit_session_goto", args = { index = index } },
  })
end

-- The shortcuts Rex ships with that prune.lua leaves in place. They are
-- bound again here so that the lock covers them.
keymap.map({
  { "cmd+t", "client.tab.new" },
  { "cmd+shift+w", "client.window.close" },
  { "cmd+-", "client.font.decrease" },
  { "cmd+=", "client.font.increase" },
  { "cmd+shift+=", "client.font.increase" },
  { "cmd+0", "client.font.reset" },
})
