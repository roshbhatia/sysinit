-- Pane actions that Rex does not ship.
local program = require("sysinit.program")

-- Shows or hides the window's floating panes, and makes the first one when
-- there is none. The quick terminal is separate: it floats over every app.
rex.action({
  name = "sysinit_float_toggle",
  title = "Toggle Floating Pane",
  category = "Pane",
  run = function(ctx)
    -- The action runs on this machine; ctx.server names the session's server.
    local api = ctx.server and rex.server(ctx.server) or rex
    local view = assert(api.call("session.view", { session_id = ctx.session_id }))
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

-- Rex names this "Float Pane"; this adds the wording the palette is
-- searched with.
rex.action({
  name = "sysinit_float_pane",
  title = "Move Pane to Floating",
  category = "Pane",
  run = function()
    rex.client.queue("pane.float")
  end,
})

rex.action({
  name = "sysinit_clear",
  title = "Clear Screen and Scrollback",
  category = "Pane",
  run = function()
    if program.owns(program.EDITORS) then
      rex.client.queue("pane.send_key", { key = "cmd+k" })
    else
      rex.block.call(program.TERMINAL, "clear", {})
    end
  end,
})

rex.action({
  name = "sysinit_edit_scrollback",
  title = "Edit Scrollback",
  category = "Pane",
  run = function(ctx)
    local screen = rex.block.call(program.TERMINAL, "format", {})
    local path = os.tmpname() .. ".txt"
    local file = assert(io.open(path, "w"))
    file:write(screen.content or "")
    file:close()
    rex.exec({ sysinit.rex, "run", "--session", ctx.session_id, "--", "nvim", path })
    -- The new tab is the last one; the app does not follow a tab the CLI made.
    rex.client.queue("client.tab.goto", { index = -1 })
  end,
})
