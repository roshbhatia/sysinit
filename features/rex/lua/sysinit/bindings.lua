-- The keymap. Rex's own cmd shortcuts stay as shipped, less the ones
-- prune.lua removes: cmd+d and cmd+shift+d split, cmd+p goes to anything,
-- cmd+up and cmd+down jump between prompts, cmd+pageup and cmd+pagedown
-- scroll. This file adds the ctrl layer and the few cmd keys that differ.
-- See keymap.lua for what `pass`, `edge`, and `always` do.
local keymap = require("sysinit.keymap")
local program = require("sysinit.program")

local EDITORS = program.EDITORS
local TRACE_KEYS = program.join(EDITORS, { "slk", "traces", "orc", "diffnav" })
local TRACE_NAV = program.join(EDITORS, { "traces", "orc" })
-- An agent harness in the foreground keeps ctrl+w for its prompt and ctrl+u
-- and ctrl+d for its transcript. Every other chord stays with Rex; ctrl+g
-- sends them to the harness.
local PROMPTS = program.join(EDITORS, sysinit.harnesses)
local TUI_SCROLL =
  program.join(PROMPTS, { "traces", "orc", "slk", "diffnav", "changes", "less", "man", "bat" })

keymap.map({
  -- Panes
  { "ctrl+s", "pane.split.down" },
  { "ctrl+v", "pane.split.right" },
  { "ctrl+m", "pane.zoom" },
  { "ctrl+n", "pane.focus_next", pass = TRACE_KEYS },
  -- An editor keeps ctrl+w for its own windows, and an agent for its prompt.
  -- Rex's own cmd+w also closes the pane, and the tab with its last pane;
  -- cmd+shift+w closes the window and leaves its session running, like a
  -- detach.
  { "ctrl+w", "client.close", pass = PROMPTS },
  -- Floating panes on f, so find moves to the slash, as in Vim.
  { "cmd+f", "sysinit_float_toggle" },
  { "ctrl+f", "sysinit_float_toggle", pass = EDITORS },
  { "cmd+/", "client.find.open" },
  { "ctrl+/", "client.find.open", pass = EDITORS },

  -- Scrollback. A program that scrolls itself keeps ctrl+u and ctrl+d; a
  -- shell does not, so ctrl+d no longer ends it. Lock the shortcuts with
  -- ctrl+g to send the keys themselves.
  { "ctrl+u", "client.scroll.lines", args = { count = -30 }, pass = TUI_SCROLL },
  { "ctrl+d", "client.scroll.lines", args = { count = 30 }, pass = TUI_SCROLL },
  { "cmd+k", "sysinit_clear" },
  { "cmd+e", "sysinit_edit_scrollback" },

  -- Tabs. Rex moves a tab with ctrl+shift+up and ctrl+shift+down.
  { "ctrl+tab", "client.tab.next", pass = { "opencode" } },
  { "ctrl+shift+tab", "client.tab.previous", pass = { "opencode" } },
  { "ctrl+t", "client.tab.new" },
  { "cmd+shift+r", "client.tab.rename" },

  -- Windows and sessions
  { "cmd+n", "sysinit_new_window" },
  { "cmd+shift+n", "sysinit_new_session" },
  { "cmd+s", "session.switch" },
  -- The tabs move between the sidebar on the left and the toolbar above the
  -- panes; Rex has no layout with tabs at the bottom.
  { "cmd+b", "client.tab_style.toggle" },
  { "cmd+i", "client.sidebar.activity.toggle" },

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

-- cmd and ctrl with a digit go to a tab of the session; ctrl+shift with a
-- digit goes to a session.
for index = 1, 9 do
  keymap.map({
    { "cmd+" .. index, "client.tab.goto", args = { index = index } },
    { "ctrl+" .. index, "client.tab.goto", args = { index = index } },
    { "ctrl+shift+" .. index, "sysinit_session_goto", args = { index = index } },
  })
end

-- The shortcuts Rex ships with that prune.lua leaves in place. They are
-- bound again here so that the lock covers them.
keymap.map({
  { "cmd+d", "pane.split.right" },
  { "cmd+shift+d", "pane.split.down" },
  { "cmd+t", "client.tab.new" },
  { "cmd+p", "pane.go_to" },
  { "cmd+g", "client.find.next" },
  { "cmd+shift+g", "client.find.previous" },
  { "cmd+shift+p", "client.palette.toggle" },
  { "cmd+shift+t", "session.undo_close" },
  { "cmd+shift+w", "client.window.close" },
  { "cmd+up", "client.prompt.previous" },
  { "cmd+down", "client.prompt.next" },
  { "cmd+home", "client.scroll.top" },
  { "cmd+end", "client.scroll.bottom" },
  { "cmd+pageup", "client.scroll.page_up" },
  { "cmd+pagedown", "client.scroll.page_down" },
  { "cmd+,", "client.settings" },
  { "cmd+-", "client.font.decrease" },
  { "cmd+=", "client.font.increase" },
  { "cmd+shift+=", "client.font.increase" },
  { "cmd+0", "client.font.reset" },
  { "ctrl+cmd+f", "client.window.fullscreen.toggle" },
  { "alt+cmd+n", "session.new.on_host" },
  { "ctrl+shift+up", "client.tab.move.backward" },
  { "ctrl+shift+down", "client.tab.move.forward" },
})
