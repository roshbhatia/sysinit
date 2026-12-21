-- Rex ships a second shortcut for most pane and tab actions. Each key below
-- has a twin in bindings.lua or is for something this setup does from the
-- palette, so the shipped binding is removed to keep the keymap small.
local shipped = {
  -- Pane focus and movement: ctrl+h/j/k/l and ctrl+n; moving is in the palette.
  "alt+cmd+left",
  "alt+cmd+right",
  "alt+cmd+up",
  "alt+cmd+down",
  "cmd+[",
  "cmd+]",
  "alt+shift+cmd+left",
  "alt+shift+cmd+right",
  "alt+shift+cmd+up",
  "alt+shift+cmd+down",
  -- Splits: cmd+d, cmd+shift+d, ctrl+s, ctrl+v.
  "cmd+enter",
  "shift+cmd+left",
  "shift+cmd+right",
  "shift+cmd+up",
  "shift+cmd+down",
  -- Zoom and floating panes: ctrl+z and ctrl+t; the quick terminal is the
  -- floating one.
  "shift+cmd+enter",
  "alt+cmd+enter",
  "alt+cmd+m",
  "alt+shift+cmd+enter",
  -- Tabs and navigation: ctrl+tab, ctrl+1 to ctrl+9.
  "shift+cmd+[",
  "shift+cmd+]",
  "alt+cmd+[",
  "alt+cmd+]",
  "alt+cmd+w",
  "alt+cmd+u",
  -- Sidebar and toolbar: cmd+b and cmd+i.
  "cmd+.",
  "alt+cmd+f",
  "alt+cmd+t",
  "alt+shift+cmd+t",
  "shift+cmd+s",
  -- Rarely used; all remain in the palette.
  "cmd+y",
  "ctrl+cmd+i",
  "shift+cmd+,",
  "shift+cmd+.",
  -- Copy mode is on ctrl+escape.
  "shift+cmd+c",
  -- Splits are on ctrl+s and ctrl+v, find on the slash, the palette on
  -- ctrl+;. The rest are palette entries.
  "cmd+d",
  "shift+cmd+d",
  "shift+cmd+n",
  "cmd+g",
  "shift+cmd+g",
  "cmd+p",
  "shift+cmd+p",
  "alt+cmd+n",
  "cmd+,",
  "ctrl+cmd+f",
  -- Scrolling is on ctrl+u, ctrl+d, and their shift twins.
  "cmd+up",
  "cmd+down",
  "cmd+home",
  "cmd+end",
  "cmd+pageup",
  "cmd+pagedown",
  "ctrl+shift+up",
  "ctrl+shift+down",
}

for _, key in ipairs(shipped) do
  rex.unbind(key)
end
