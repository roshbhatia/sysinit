-- The binding functions every other module uses. A ctrl chord that an
-- editor, shell, or TUI already owns is passed to that program; its cmd twin
-- always reaches Rex.
local program = require("sysinit.program")

local M = {}

-- The lock is kept in a file so a config reload does not clear it while the
-- red border, a setting the app keeps, still shows it.
local LOCK = os.getenv("HOME") .. "/.local/state/sysinit/rex-locked"

local function lock_read()
  local file = io.open(LOCK, "r")
  if file then
    file:close()
  end
  return file ~= nil
end

local locked = lock_read()

-- Only an action can queue client actions, so every key is bound to this
-- action instead of a Lua key handler. The key goes to the focused terminal
-- while the shortcuts are locked or a listed program is in the foreground.
rex.action({
  name = "sysinit_key",
  title = "Shortcut or Program Key",
  args = {
    key = "string",
    action = "string",
    args = "object?",
    pass = "array?",
    send = "object?",
    edge = "string?",
  },
  run = function(_, a)
    ---@type boolean?
    local passed = locked or nil
    if not passed and a.edge then
      passed = program.editor_takes(a.edge)
    end
    if passed == nil then
      passed = a.pass ~= nil and program.owns(a.pass)
    end
    local sent = not passed and a.send and a.send[program.foreground()]
    if sent then
      rex.client.queue("pane.send_key", { key = sent })
    elseif passed then
      rex.client.queue("pane.send_key", { key = a.key })
    elseif a.action:find(".", 1, true) then
      rex.client.queue(a.action, a.args)
    else
      -- A name without a dot is an action from this configuration.
      rex.invoke(a.action, a.args)
    end
  end,
})

-- Binds one row of a keymap:
--   { key, action, args = {...}, pass = {programs}, send = {program = key},
--     edge = "h", always = true }
-- `pass` names the programs that keep the key, `send` the programs that get
-- another key in its place, and `edge` the direction
-- Neovim is asked about before the key moves between Rex panes. A row with
-- `always` skips the lock.
function M.bind(row)
  local key, action = row[1], row[2]
  if row.always then
    rex.bind(key, action, row.args)
    return
  end
  rex.bind(key, "sysinit_key", {
    key = key,
    action = action,
    args = row.args,
    pass = row.pass,
    send = row.send,
    edge = row.edge,
  })
end

function M.map(rows)
  for _, row in ipairs(rows) do
    M.bind(row)
  end
end

-- ctrl+g locks shortcuts until it is pressed again. A key mode would cover
-- the pane with its hint list, so the lock is a flag that sysinit_key reads,
-- and a red border on the active pane marks it.
rex.action({
  name = "sysinit_toggle_key_lock",
  title = "Lock or Unlock Shortcuts",
  run = function()
    locked = not locked
    if locked then
      local file = io.open(LOCK, "w")
      if file then
        file:close()
      end
    else
      os.remove(LOCK)
    end
    rex.client.queue("client.setting.interface.active_panes.active_border_color", {
      value = locked and "red" or "accent",
    })
    -- The app repaints the border only when the highlight itself changes.
    rex.client.queue("client.setting.interface.active_panes.active_border", { value = false })
    rex.client.queue("client.setting.interface.active_panes.active_border", { value = true })
  end,
})
rex.bind("ctrl+g", "sysinit_toggle_key_lock")

return M
