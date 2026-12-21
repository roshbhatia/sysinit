-- New Rex sessions on this machine or a saved host.
local sessions = require("sysinit.sessions")

local M = { here = "This machine" }
local HERE = M.here

-- Runs the rex CLI and returns what it printed, decoded.
---@return table
function M.cli(...)
  local result, err = rex.exec({ sysinit.rex, ... })
  if not result then
    error("rex: " .. tostring(err))
  elseif not result.ok then
    error("rex " .. table.concat({ ... }, " ") .. ": " .. result.stderr)
  end
  return result.stdout ~= "" and rex.json.decode(result.stdout) or {}
end
local cli = M.cli

-- A host shows a session to one of its clients, and knows this app by the
-- label the app has on this machine.
local function app_label()
  for _, client in ipairs(cli("client", "list", "--json").clients or {}) do
    if client.info and client.info.kind == "app" then
      return client.info.label
    end
  end
  error("this app is not a client of its own server")
end

-- Shows a session of `host` in this app; nil is this machine.
function M.show(host, session_id)
  if not host then
    return { session_id = session_id }
  end
  cli("-S", host, "-C", app_label(), "do", "session.select", "session_id=" .. session_id)
  return nil
end

function M.hosts()
  return cli("hosts", "--json").hosts or {}
end

sessions.register({
  name = "rex",
  title = "Rex Hosts",
  icon = "terminal",
  rows = function()
    local rows = { { name = HERE, icon = "terminal" } }
    for _, entry in ipairs(M.hosts()) do
      rows[#rows + 1] = { name = entry.host.label, icon = entry.host.icon }
    end
    return rows
  end,
  -- A typed name is taken as a host too, so ssh://HOST also works.
  open = function(name)
    if name == HERE then
      local created = assert(rex.call("session.create", {
        initial_windows = { sessions.tab(nil, os.getenv("HOME")) },
      }))
      return { session_id = created.session_id }
    end
    return M.show(name, cli("-S", name, "new", "--json").session_id)
  end,
})

return M
