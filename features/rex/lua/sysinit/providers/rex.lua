-- Rex sessions on this machine or a saved host. The app has the host list
-- and asks which one.
local sessions = require("sysinit.sessions")

sessions.register({
  name = "rex",
  title = "Rex Hosts",
  icon = "terminal",
  open = function()
    rex.client.queue("session.new.on_host")
    return nil
  end,
})
