-- This script runs on the Mac. The focused session can be on any Rex host.
local options = rex.args
local prefs = os.getenv("HOME") .. "/Library/Preferences/com.superlogical.rex.plist"
local last_focus, session_id, server
local tinted

local function output(argv, stdin)
  local result = rex.exec(argv, { stdin = stdin })
  return result and result.ok and result.stdout or nil
end

local function focused_server(host_id)
  if not host_id then
    return rex
  end
  local hosts = rex.call("hosts.list", {})
  for _, host in ipairs(hosts and hosts.hosts or {}) do
    if host.id == "host:" .. host_id:lower() then
      return rex.server(host.label)
    end
  end
end

local function single_pane(view)
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then
      -- A zoomed float covers every layer. A zoomed tile sits behind floats.
      if window.zoomed_block_id and window.zoomed_block_id ~= window.tiled_zoomed_block_id then
        return true
      end
      local visible = 0
      for _, layer in ipairs(window.layers) do
        if layer.state ~= "minimized" then
          local tiled_zoom = layer.kind == "tiled" and window.tiled_zoomed_block_id
          visible = visible + (tiled_zoom and 1 or #layer.blocks)
        end
      end
      return visible == 1
    end
  end
  return false
end

local function target()
  local windows = output({ options.rift, "query", "windows" })
  for _, window in ipairs(windows and rex.json.decode(windows) or {}) do
    if window.is_focused and window.bundle_id == "com.superlogical.rex" then
      local focus = output({
        "/usr/bin/plutil",
        "-extract",
        "Workspace\\.lastFocusedSession",
        "raw",
        "-o",
        "-",
        prefs,
      })
      if not focus then
        return
      end
      if focus ~= last_focus or not server then
        local decoded = output({ "/usr/bin/base64", "-D" }, focus)
        local session = decoded and rex.json.decode(decoded)
        if not session then
          return
        end
        if server then
          server.call("session.detach", { session_id = session_id })
        end
        session_id, server = session.sessionID, focused_server(session.externalServerID)
        last_focus = nil
        if server and server.call("session.attach", { session_id = session_id }) then
          last_focus = focus
        else
          return
        end
      end
      local view = server.call("session.view", { session_id = session_id })
      if not view then
        last_focus = nil
        return
      end
      if single_pane(view) then
        return window.window_server_id
      end
    end
  end
end

local function color(window, value)
  return output({ options.borders, "apply-to=" .. window, "active_color=" .. value })
end

local function update()
  local lock = io.open(options.lock, "r")
  if lock then
    lock:close()
  end
  local window = lock and target() or nil
  if tinted ~= window then
    if tinted then
      color(tinted, options.normal)
      tinted = nil
    end
    if window and color(window, options.red) then
      tinted = window
    end
  end
  if not lock then
    rex.stop(0)
  end
end

update()
rex.every(0.5, update)
