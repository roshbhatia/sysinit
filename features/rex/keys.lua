-- Each ctrl chord that an editor, shell, or TUI already owns is passed to that
-- program; its cmd twin always reaches Rex.
local TERMINAL = "com.superlogical.terminal"

local EDITORS = { "nvim", "vim", "hx" }
local SHELLS = { "zsh", "bash", "fish", "sh", "nu" }

local function join(...)
  local out = {}
  for _, list in ipairs({ ... }) do
    for _, name in ipairs(list) do
      out[#out + 1] = name
    end
  end
  return out
end

local READLINE = join(EDITORS, SHELLS)
local APP_KEYS = join(EDITORS, { "slk" })
local TRACE_KEYS = join(APP_KEYS, { "traces", "orc", "diffnav" })
local TRACE_NAV = join(EDITORS, { "traces", "orc" })
local TUI_SCROLL = join(READLINE, { "traces", "orc", "slk", "diffnav", "changes" })

local function foreground()
  local ok, result = pcall(rex.block.call, TERMINAL, "process", {})
  if not ok or type(result) ~= "table" then
    return nil
  end
  local process = result.foreground or result.child
  return process and process.name or nil
end

local function owns(names)
  local name = foreground()
  for _, candidate in ipairs(names) do
    if name == candidate then
      return true
    end
  end
  return false
end

local locked = false

-- Neovim sets its title to "nvim[hl] file", naming the directions in which
-- it still has a window. The title also arrives from Neovim over ssh, where
-- the foreground process is only ssh. Returns nil when no such title is set.
local function editor_takes(letter)
  local ok, result = pcall(rex.block.call, TERMINAL, "title", {})
  if not ok or type(result) ~= "table" then
    return nil
  end
  local edges = (result.title or ""):match("^nvim%[([hjkl]*)%]")
  if not edges then
    return nil
  end
  return edges:find(letter, 1, true) ~= nil
end

-- Only an action can queue client actions, so every ctrl chord is bound to
-- this action instead of a Lua key handler. The chord goes to the focused
-- terminal while shortcuts are locked or a listed program is in the foreground.
rex.action({
  name = "sysinit_key",
  title = "Shortcut or Program Key",
  args = {
    key = "string",
    action = "string",
    args = "object?",
    pass = "array?",
    edge = "string?",
  },
  run = function(_, a)
    local program = locked
    if not program and a.edge then
      program = editor_takes(a.edge)
    end
    if program == nil then
      program = a.pass ~= nil and owns(a.pass)
    end
    if program then
      rex.client.queue("pane.send_key", { key = a.key })
    elseif a.action:find(".", 1, true) then
      rex.client.queue(a.action, a.args)
    else
      -- A name without a dot is an action from this configuration.
      rex.invoke(a.action, a.args)
    end
  end,
})

-- A cmd chord always reaches Rex.
local function smart(key, action, args, passthrough, edge)
  if key:find("ctrl+", 1, true) and not key:find("cmd+", 1, true) then
    rex.bind(key, "sysinit_key", {
      key = key,
      action = action,
      args = args,
      pass = passthrough,
      edge = edge,
    })
  else
    rex.bind(key, action, args)
  end
end

local function both(key, action, args, passthrough)
  smart("ctrl+" .. key, action, args, passthrough)
  smart("cmd+" .. key, action, args)
end

-- ctrl+g locks shortcuts until it is pressed again. A key mode would cover
-- the terminal with its hint list, so the lock is a flag, and a red border
-- on the active pane marks it.
rex.action({
  name = "sysinit_toggle_key_lock",
  title = "Lock or Unlock Shortcuts",
  run = function()
    locked = not locked
    rex.client.queue("client.setting.interface.active_panes.active_border_color", {
      value = locked and "red" or "accent",
    })
  end,
})
rex.bind("ctrl+g", "sysinit_toggle_key_lock")

-- Panes
smart("ctrl+s", "pane.split.down")
smart("ctrl+v", "pane.split.right")
smart("ctrl+m", "pane.zoom")
smart("ctrl+n", "pane.focus_next", nil, TRACE_KEYS)
-- The quick terminal on alt+minus is the only floating terminal; Rex's own
-- shortcuts for a best-fit split and for floating panes are removed.
rex.unbind("cmd+enter")
rex.unbind("alt+cmd+enter")
smart("cmd+ctrl+p", "pane.go_to")
smart("ctrl+f", "thumbs", nil, EDITORS)

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  smart("ctrl+" .. key, "pane.focus." .. direction, nil, TRACE_NAV, key)
  smart("ctrl+shift+" .. key, "pane.resize", { direction = direction, amount = 3 }, EDITORS)
end
-- ctrl+w closes the pane, and the tab with its last pane. Closing a window
-- leaves its session running, as detaching did in WezTerm.
smart("ctrl+w", "client.close")
smart("cmd+w", "client.tab.close")
smart("cmd+shift+w", "client.window.close")

-- Tabs
smart("ctrl+tab", "client.tab.next", nil, { "opencode" })
smart("ctrl+shift+tab", "client.tab.previous", nil, { "opencode" })
smart("ctrl+t", "client.tab.new")
smart("cmd+t", "client.tab.new")
smart("cmd+shift+r", "client.tab.rename")
smart("ctrl+shift+,", "client.tab.move.backward")
smart("ctrl+shift+.", "client.tab.move.forward")
for index = 1, 9 do
  both(tostring(index), "client.tab.goto", { index = index })
end

-- Windows and sessions
smart("cmd+n", "client.window.new")
smart("cmd+shift+n", "session.new")
smart("cmd+s", "session.switch")
smart("cmd+ctrl+f", "client.window.fullscreen.toggle")
smart("cmd+b", "client.sidebar.toggle")

-- Palette, config, clipboard
smart("cmd+r", "client.config.reload")
smart("ctrl+;", "client.palette.toggle")
smart("ctrl+shift+p", "client.palette.toggle")
smart("cmd+shift+p", "client.palette.toggle")
smart("cmd+c", "pane.copy")
smart("ctrl+shift+c", "pane.copy")
smart("cmd+v", "pane.paste")

-- Font size
smart("cmd+-", "client.font.decrease")
smart("cmd+=", "client.font.increase")
smart("cmd+0", "client.font.reset")

-- Search and copy mode
smart("ctrl+shift+x", "pane.copy_mode.enter")
smart("ctrl+/", "client.find.open", nil, EDITORS)
smart("cmd+/", "client.find.open")

-- Scrolling
smart("ctrl+u", "client.scroll.lines", { count = -40 }, TUI_SCROLL)
smart("ctrl+d", "client.scroll.lines", { count = 40 }, TUI_SCROLL)
smart("cmd+u", "client.scroll.lines", { count = -40 })
smart("cmd+d", "client.scroll.lines", { count = 40 })
smart("ctrl+shift+u", "client.scroll.top", nil, EDITORS)
smart("ctrl+shift+d", "client.scroll.bottom", nil, EDITORS)
smart("ctrl+shift+up", "client.prompt.previous", nil, EDITORS)
smart("ctrl+shift+down", "client.prompt.next", nil, EDITORS)

-- cmd+k clears the screen and scrollback, as it did before.
rex.action({
  name = "sysinit_clear",
  title = "Clear Screen and Scrollback",
  run = function()
    if owns(EDITORS) then
      rex.client.queue("pane.send_key", { key = "cmd+k" })
    else
      rex.block.call(TERMINAL, "clear", {})
    end
  end,
})
rex.bind("cmd+k", "sysinit_clear")

-- cmd+e opens the pane's scrollback in the editor, in a new tab.
rex.action({
  name = "sysinit_edit_scrollback",
  title = "Edit Scrollback",
  run = function()
    local screen = rex.block.call(TERMINAL, "format", {})
    local path = os.tmpname() .. ".txt"
    local file = assert(io.open(path, "w"))
    file:write(screen.content or "")
    file:close()
    rex.exec({ sysinit.rex, "run", "--", os.getenv("EDITOR") or "nvim", path })
  end,
})
rex.bind("cmd+e", "sysinit_edit_scrollback")
