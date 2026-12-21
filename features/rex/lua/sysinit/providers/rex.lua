-- Plain Rex sessions: an empty one, or one with a name.
local sessions = require("sysinit.sessions")

sessions.register({
  name = "rex",
  title = "Rex session",
  rows = function()
    return { { name = "", title = "Empty session", icon = "terminal", detail = "Rex" } }
  end,
  open = function(name)
    if name == "" then
      rex.client.queue("session.new")
      return nil
    end
    local tabs = { sessions.tab(name, os.getenv("HOME")) }
    local created = assert(rex.call("session.create", { label = name, initial_windows = tabs }))
    return { session_id = created.session_id }
  end,
})
