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

-- Only an action can queue client actions, so every ctrl chord is bound to
-- this action instead of a Lua key handler. The chord goes to the focused
-- terminal while shortcuts are locked or a listed program is in the foreground.
rex.action({
  name = "sysinit_key",
  title = "Shortcut or Program Key",
  args = { key = "string", action = "string", args = "object?", pass = "array?" },
  run = function(_, a)
    if locked or (a.pass and owns(a.pass)) then
      rex.client.queue("pane.send_key", { key = a.key })
    else
      rex.client.queue(a.action, a.args)
    end
  end,
})

-- A cmd chord always reaches Rex.
local function smart(key, action, args, passthrough)
  if key:find("ctrl+", 1, true) and not key:find("cmd+", 1, true) then
    rex.bind(key, "sysinit_key", { key = key, action = action, args = args, pass = passthrough })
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
smart("ctrl+shift+s", "pane.split.down")
smart("ctrl+shift+v", "pane.split.right")
smart("cmd+shift+v", "pane.split.right")
smart("ctrl+m", "pane.zoom")
smart("ctrl+n", "pane.focus_next", nil, TRACE_KEYS)
smart("cmd+f", "pane.new_floating")
smart("cmd+ctrl+p", "pane.go_to")
smart("ctrl+shift+f", "pane.go_to")

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  smart("ctrl+" .. key, "pane.focus." .. direction, nil, TRACE_NAV)
  smart("ctrl+shift+" .. key, "pane.resize", { direction = direction, amount = 3 }, EDITORS)
  rex.bind("resize/" .. key, "pane.resize", { direction = direction, amount = 3 })
end
for _, direction in ipairs({ "left", "right", "up", "down" }) do
  smart("cmd+ctrl+" .. direction, "pane.resize", { direction = direction, amount = 3 })
end
rex.mode("resize", { exclusive = true })
rex.action({
  name = "sysinit_resize_mode",
  title = "Resize Panes",
  run = function()
    rex.client.queue("client.mode.enter", { name = "resize" })
  end,
})

both("w", "client.close")
smart("ctrl+shift+w", "client.close")
smart("cmd+shift+w", "client.close")

-- Tabs
smart("ctrl+tab", "client.tab.next", nil, { "opencode" })
smart("ctrl+shift+tab", "client.tab.previous", nil, { "opencode" })
smart("ctrl+t", "client.tab.new")
smart("cmd+t", "client.tab.new")
smart("ctrl+shift+t", "client.tab.new", nil, { "opencode" })
smart("cmd+shift+t", "client.tab.new")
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
smart("cmd+;", "client.palette.toggle")
smart("cmd+shift+;", "client.palette.toggle")
smart("ctrl+;", "client.palette.toggle")
smart("ctrl+shift+p", "client.palette.toggle")
smart("cmd+shift+p", "client.palette.toggle")
smart("cmd+c", "pane.copy")
smart("ctrl+shift+c", "pane.copy")
smart("cmd+v", "pane.paste")

-- Font size
both("-", "client.font.decrease")
both("=", "client.font.increase")
both("0", "client.font.reset")

-- Search and copy mode
smart("ctrl+escape", "pane.copy_mode.enter")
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
