-- Rex keeps a session on its host until it is closed, so the open sessions
-- are the record of past work. This lists them across this machine and the
-- saved hosts.
local sessions = require("sysinit.sessions")
local hosts = require("sysinit.providers.rex")

-- A row's name is the session, after its host and a space when it is not on
-- this machine. Neither part holds a space.
sessions.register({
  name = "open",
  title = "Open Sessions",
  icon = "rectangle.stack",
  rows = function()
    local rows = {}
    for _, session in ipairs(assert(rex.call("session.list")).sessions or {}) do
      rows[#rows + 1] = {
        name = session.session_id,
        title = session.label or session.session_id,
        detail = hosts.here,
        icon = "terminal",
      }
    end
    for _, entry in ipairs(hosts.hosts()) do
      local host = entry.host.label
      -- A host that does not answer in time has no rows.
      local ok, listed =
        pcall(hosts.cli, "-S", host, "--timeout", "3s", "session", "list", "--json")
      for _, session in ipairs(ok and listed.sessions or {}) do
        rows[#rows + 1] = {
          name = host .. " " .. session.session_id,
          title = session.label or session.session_id,
          detail = host,
          icon = entry.host.icon,
        }
      end
    end
    return rows
  end,
  open = function(name)
    local host, session_id = name:match("^(%S+) (session:%S+)$")
    session_id = session_id or name:match("^session:%S+$")
    if not session_id then
      error("pick a session from the list", 0)
    end
    return hosts.show(host, session_id)
  end,
})
