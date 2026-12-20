-- alt+minus shows or hides one floating Rex window in the middle of the
-- screen, as `scratchpad show` does in i3. The window shows a Rex session
-- named "scratchpad", so its programs keep running while it is hidden.
local json = require("sysinit.pkg.utils.json_loader")

local M = {}

local BUNDLE = "com.superlogical.rex"
local SESSION = "scratchpad"
local SUFFIX = " - " .. SESSION
local SIZE = 0.6

local config = {}

---@param args string[]
---@return string
local function command(args)
  local parts = {}
  for _, arg in ipairs(args) do
    parts[#parts + 1] = "'" .. arg:gsub("'", "'\\''") .. "'"
  end
  return table.concat(parts, " ")
end

---@param program string
---@param args string[]
---@return string output
---@return boolean ok
local function run(program, args)
  local output, ok = hs.execute(command({ program, table.unpack(args) }) .. " 2>/dev/null")
  return output or "", ok == true
end

---@return table|nil
local function find()
  local app = hs.application.get(BUNDLE)
  if not app then
    return nil
  end
  for _, win in ipairs(app:allWindows()) do
    if win:title():sub(-#SUFFIX) == SUFFIX then
      return win
    end
  end
  return nil
end

---@param win table
local function center(win)
  local screen = (hs.mouse.getCurrentScreen() or win:screen()):frame()
  local width, height = screen.w * SIZE, screen.h * SIZE
  win:setFrame({
    x = screen.x + (screen.w - width) / 2,
    y = screen.y + (screen.h - height) / 2,
    w = width,
    h = height,
  }, 0)
end

-- Rift tiles every Rex window; this one must float to keep its place.
---@param win table
local function float(win)
  local output = hs.execute(command({ config.riftCli, "query", "windows" }) .. " 2>/dev/null")
  local windows = hs.json.decode(output or "") or {}
  for _, entry in ipairs(windows) do
    if entry.id and entry.id.idx == win:id() and entry.is_floating == false then
      win:focus()
      hs.execute(command({ config.riftCli, "execute", "window", "toggle-float" }))
    end
  end
end

---@return string|nil
local function sessionId()
  local function lookup()
    local sessions = (hs.json.decode((run(config.rex, { "api", "call", "session.list" }))) or {}).sessions
      or {}
    for _, session in ipairs(sessions) do
      if session.label == SESSION then
        return session.session_id
      end
    end
    return nil
  end
  local id = lookup()
  if not id then
    -- Hammerspoon's own shell and directory are not the terminal's.
    local args = { "session", "new", SESSION, "--cwd", os.getenv("HOME"), "--shell", "none", "--" }
    for _, word in ipairs(config.terminalShell) do
      args[#args + 1] = word
    end
    run(config.rex, args)
    id = lookup()
  end
  return id
end

local function create()
  local id = sessionId()
  if not id then
    hs.alert.show("Cannot create the Rex scratchpad session", nil, nil, 2)
    return
  end
  local _, opened = run(config.rexApp, { "client.window.new" })
  if not opened then
    hs.application.launchOrFocusByBundleID(BUNDLE)
  end
  -- The new window is the key window once it exists; then it can change session.
  hs.timer.doAfter(0.6, function()
    run(config.rexApp, { "session.select", "session_id=" .. id })
    local deadline = hs.timer.secondsSinceEpoch() + 5
    hs.timer.waitUntil(function()
      return find() ~= nil or hs.timer.secondsSinceEpoch() > deadline
    end, function()
      local win = find()
      if win then
        float(win)
        -- Rift moves the window when it starts to float; place it afterwards.
        hs.timer.doAfter(0.3, function()
          center(win)
          win:focus()
        end)
      end
    end, 0.1)
  end)
end

function M.toggle()
  local win = find()
  if not win then
    create()
  elseif win:isMinimized() then
    win:unminimize()
    center(win)
    win:focus()
  elseif win == hs.window.focusedWindow() then
    win:minimize()
  else
    center(win)
    win:focus()
  end
end

---@param overrides table|nil
function M.setup(overrides)
  config = overrides or json.load_json_file(json.get_config_path("launcher_config.json")) or {}
  if not (config.rex and config.rexApp and config.riftCli and config.terminalShell) then
    return
  end
  hs.hotkey.bind({ "alt" }, "-", M.toggle)
end

return M
