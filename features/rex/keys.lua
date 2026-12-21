-- Each ctrl chord that an editor, shell, or TUI already owns is passed to that
-- program; its cmd twin always reaches Rex.
local TERMINAL = "com.superlogical.terminal"

local EDITORS = { "nvim", "vim", "hx" }

local function join(...)
  local out = {}
  for _, list in ipairs({ ... }) do
    for _, name in ipairs(list) do
      out[#out + 1] = name
    end
  end
  return out
end

local TRACE_KEYS = join(EDITORS, { "slk", "traces", "orc", "diffnav" })
local TRACE_NAV = join(EDITORS, { "traces", "orc" })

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
    ---@type boolean?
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

-- Rex's own cmd shortcuts stay as shipped, less the ones prune.lua removes:
-- cmd+d and cmd+shift+d split, cmd+p goes to anything, cmd+up
-- and cmd+down jump between prompts, cmd+pageup and cmd+pagedown scroll.
-- This file adds the ctrl layer and the few cmd keys that differ.

-- Panes
smart("ctrl+s", "pane.split.down")
smart("ctrl+v", "pane.split.right")
smart("ctrl+m", "pane.zoom")
smart("ctrl+n", "pane.focus_next", nil, TRACE_KEYS)
-- cmd+f and ctrl+f show or hide the window's floating panes, and make the
-- first one when there is none. The quick terminal on alt+minus is separate:
-- it floats over every app.
rex.action({
  name = "sysinit_float_toggle",
  title = "Toggle Floating Pane",
  category = "Pane",
  run = function(ctx)
    local view = assert(rex.call("session.view", { session_id = ctx.session_id }))
    for _, window in ipairs(view.windows or {}) do
      if window.window_id == view.active_window_id then
        for _, layer in ipairs(window.layers or {}) do
          if layer.kind ~= "tiled" then
            rex.client.queue("pane.minimize_all_floating")
            return
          end
        end
      end
    end
    rex.client.queue("pane.new_floating")
  end,
})
rex.bind("cmd+f", "sysinit_float_toggle")
smart("ctrl+f", "sysinit_float_toggle", nil, EDITORS)
-- Find moves to the slash, as in Vim.
rex.bind("cmd+/", "client.find.open")
smart("ctrl+/", "client.find.open", nil, EDITORS)
for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  smart("ctrl+" .. key, "pane.focus." .. direction, nil, TRACE_NAV, key)
  smart("ctrl+shift+" .. key, "pane.resize", { direction = direction, amount = 3 }, EDITORS)
end
-- ctrl+w and Rex's own cmd+w close the pane, and the tab with its last pane.
-- cmd+shift+w, also Rex's own, closes the window and leaves its session
-- running, like a detach.
smart("ctrl+w", "client.close")

-- Tabs. Rex moves a tab with ctrl+shift+up and ctrl+shift+down.
smart("ctrl+tab", "client.tab.next", nil, { "opencode" })
smart("ctrl+shift+tab", "client.tab.previous", nil, { "opencode" })
smart("ctrl+t", "client.tab.new")
smart("cmd+shift+r", "client.tab.rename")
for index = 1, 9 do
  both(tostring(index), "client.tab.goto", { index = index })
end

-- Windows and sessions. A new window alone mirrors the focused session; a
-- new session gives it its own tabs, a fresh shell, and a sidebar entry.
rex.action({
  name = "sysinit_new_window",
  title = "New Window With Its Own Session",
  run = function()
    rex.client.queue("client.window.new")
    rex.client.queue("session.new")
  end,
})
rex.bind("cmd+n", "sysinit_new_window")
smart("cmd+shift+n", "session.new")
smart("cmd+s", "session.switch")
-- work.lua opens a Seshy sesh as a Rex session with one tab per repository.
smart("cmd+o", "sysinit_sesh")
smart("cmd+b", "client.sidebar.toggle")
smart("cmd+i", "client.sidebar.activity.toggle")
smart("cmd+j", "sysinit_review")

-- Palette, config, clipboard
smart("cmd+r", "client.config.reload")
smart("ctrl+;", "client.palette.toggle")
smart("ctrl+shift+p", "client.palette.toggle")
smart("ctrl+shift+c", "pane.copy")
smart("ctrl+shift+v", "pane.paste")
-- paste.lua sends a copied image through ssh; anything else pastes as usual.
smart("cmd+v", "sysinit_paste")

-- Copy mode moves with Vim keys; y copies and leaves it.
smart("ctrl+escape", "pane.copy_mode.enter")
smart("ctrl+shift+x", "pane.copy_mode.enter")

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
  run = function(ctx)
    local screen = rex.block.call(TERMINAL, "format", {})
    local path = os.tmpname() .. ".txt"
    local file = assert(io.open(path, "w"))
    file:write(screen.content or "")
    file:close()
    rex.exec({ sysinit.rex, "run", "--session", ctx.session_id, "--", "nvim", path })
    -- The new tab is the last one; the app does not follow a tab the CLI made.
    rex.client.queue("client.tab.goto", { index = -1 })
  end,
})
rex.bind("cmd+e", "sysinit_edit_scrollback")
