-- Rex sessions on this machine or a saved host. A typed name is taken as a
-- host too, so an address such as ssh://HOST also works.
local sessions = require("sysinit.sessions")

local HERE = "This machine"

local function cli(...)
  local result, err = rex.exec({ sysinit.rex, ... })
  if not result then
    error("rex: " .. tostring(err))
  elseif not result.ok then
    error("rex " .. table.concat({ ... }, " ") .. ": " .. result.stderr)
  end
  return rex.json.decode(result.stdout)
end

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

sessions.register({
  name = "rex",
  title = "Rex Hosts",
  icon = "terminal",
  rows = function()
    local rows = { { name = HERE, icon = "terminal" } }
    for _, entry in ipairs(cli("hosts", "--json").hosts or {}) do
      rows[#rows + 1] = { name = entry.host.label, icon = entry.host.icon }
    end
    return rows
  end,
  open = function(name)
    if name == HERE then
      local created = assert(rex.call("session.create", {
        initial_windows = { sessions.tab(nil, os.getenv("HOME")) },
      }))
      return { session_id = created.session_id }
    end
    local created = cli("-S", name, "new", "--json")
    rex.exec({
      sysinit.rex,
      "-S",
      name,
      "-C",
      app_label(),
      "do",
      "session.select",
      "session_id=" .. created.session_id,
    })
    return nil
  end,
})
