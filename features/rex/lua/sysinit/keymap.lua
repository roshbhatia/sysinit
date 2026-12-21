-- The binding functions every other module uses. A ctrl chord that an
-- editor, shell, or TUI already owns is passed to that program; its cmd twin
-- always reaches Rex.
local program = require("sysinit.program")

local M = {}

-- Only an action can queue client actions, so every ctrl chord is bound to
-- this action instead of a Lua key handler. The chord goes to the focused
-- terminal while a listed program is in the foreground.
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
    local passed = nil
    if a.edge then
      passed = program.editor_takes(a.edge)
    end
    if passed == nil then
      passed = a.pass ~= nil and program.owns(a.pass)
    end
    if passed then
      rex.client.queue("pane.send_key", { key = a.key })
    elseif a.action:find(".", 1, true) then
      rex.client.queue(a.action, a.args)
    else
      -- A name without a dot is an action from this configuration.
      rex.invoke(a.action, a.args)
    end
  end,
})

-- Every key bound here is recorded so the locked mode can take it back.
local bound = {}

local function bind(key, action, args)
  bound[#bound + 1] = key
  rex.bind(key, action, args)
end

-- Binds one row of a keymap:
--   { key, action, args = {...}, pass = {programs}, edge = "h" }
-- `pass` names the programs that keep a ctrl chord, and `edge` the direction
-- Neovim is asked about before the chord moves between Rex panes.
function M.bind(row)
  local key, action = row[1], row[2]
  if key:find("ctrl+", 1, true) and not key:find("cmd+", 1, true) then
    bind(key, "sysinit_key", {
      key = key,
      action = action,
      args = row.args,
      pass = row.pass,
      edge = row.edge,
    })
  else
    bind(key, action, row.args)
  end
end

function M.map(rows)
  for _, row in ipairs(rows) do
    M.bind(row)
  end
end

-- ctrl+g locks shortcuts until it is pressed again: every recorded key and
-- every key in `shipped` sends itself to the program while the locked mode
-- is active. A red border on the active pane marks the lock.
local function lock(mode_action, color)
  return function()
    rex.client.queue("client.setting.interface.active_panes.active_border_color", {
      value = color,
    })
    rex.client.queue(mode_action, { name = "locked" })
  end
end

rex.action({
  name = "sysinit_lock_keys",
  title = "Lock Shortcuts",
  run = lock("client.mode.enter", "red"),
})
rex.action({
  name = "sysinit_unlock_keys",
  title = "Unlock Shortcuts",
  run = lock("client.mode.exit_all", "accent"),
})

-- Call last, after every module and plugin has bound its keys. `kept` names
-- the keys that still work while locked.
function M.lock(shipped, kept)
  rex.bind("ctrl+g", "sysinit_lock_keys")
  rex.bind("locked/ctrl+g", "sysinit_unlock_keys")
  local skip = {}
  for _, key in ipairs(kept) do
    skip[key] = true
  end
  -- Escape would leave the mode, so it is sent on as well.
  for _, key in ipairs(program.join(bound, shipped, { "escape" })) do
    if not skip[key] then
      rex.bind("locked/" .. key, "pane.send_key", { key = key })
    end
  end
end

return M
