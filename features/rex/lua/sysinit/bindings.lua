-- The keymap. Rex's own cmd shortcuts stay as shipped, less the ones
-- prune.lua removes: cmd+d and cmd+shift+d split, cmd+p goes to anything,
-- cmd+up and cmd+down jump between prompts, cmd+pageup and cmd+pagedown
-- scroll. This file adds the ctrl layer and the few cmd keys that differ.
-- See keymap.lua for what `pass` and `edge` do.
local keymap = require("sysinit.keymap")
local program = require("sysinit.program")

local EDITORS = program.EDITORS
local TRACE_KEYS = program.join(EDITORS, { "slk", "traces", "orc", "diffnav" })
local TRACE_NAV = program.join(EDITORS, { "traces", "orc" })
-- An agent harness in the foreground keeps the chords its prompt and
-- transcript use. Pane focus, the lock, and every cmd key stay with Rex;
-- ctrl+g sends the rest.
local PROMPTS = program.join(EDITORS, sysinit.harnesses)
local TUI_SCROLL =
  program.join(PROMPTS, { "traces", "orc", "slk", "diffnav", "changes", "less", "man", "bat" })

keymap.map({
  -- Panes
  { "ctrl+s", "pane.split.down", pass = sysinit.harnesses },
  { "ctrl+v", "pane.split.right", pass = sysinit.harnesses },
  { "ctrl+m", "pane.zoom" },
  { "ctrl+n", "pane.focus_next", pass = program.join(TRACE_KEYS, sysinit.harnesses) },
  -- An editor keeps ctrl+w for its own windows, and an agent for its prompt.
  -- Rex's own cmd+w also closes the pane, and the tab with its last pane;
  -- cmd+shift+w closes the window and leaves its session running, like a
  -- detach.
  { "ctrl+w", "client.close", pass = PROMPTS },
  -- Floating panes on f, so find moves to the slash, as in Vim.
  { "cmd+f", "sysinit_float_toggle" },
  { "ctrl+f", "sysinit_float_toggle", pass = PROMPTS },
  { "cmd+/", "client.find.open" },
  { "ctrl+/", "client.find.open", pass = PROMPTS },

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
  { "ctrl+t", "client.tab.new", pass = sysinit.harnesses },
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
  -- pastes as usual.
  { "ctrl+shift+c", "pane.copy" },
  { "ctrl+shift+v", "pane.paste" },
  { "cmd+v", "sysinit_paste" },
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

-- The shortcuts that this file does not bind and prune.lua leaves in place:
-- the ones Rex ships with, and the one Leaf's plugin adds.
local SHIPPED = {
  "cmd+d",
  "cmd+shift+d",
  "cmd+t",
  "cmd+p",
  "cmd+g",
  "cmd+shift+g",
  "cmd+shift+p",
  "cmd+shift+t",
  "cmd+shift+w",
  "cmd+up",
  "cmd+down",
  "cmd+home",
  "cmd+end",
  "cmd+pageup",
  "cmd+pagedown",
  "cmd+,",
  "cmd+-",
  "cmd+=",
  "cmd+shift+=",
  "cmd+0",
  "ctrl+cmd+f",
  "alt+cmd+n",
  "ctrl+shift+up",
  "ctrl+shift+down",
  "cmd+shift+a",
}

-- Paste still works while the shortcuts are locked.
keymap.lock(SHIPPED, { "cmd+v" })
