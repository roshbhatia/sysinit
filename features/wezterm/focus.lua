local wezterm = require("wezterm")

return function(path)
  local attaching = false
  wezterm.on("update-status", function(gui_window)
    if attaching then
      return
    end
    local file = io.open(path, "r")
    if not file then
      return
    end
    local body = file:read("*a")
    file:close()
    local ok, request = pcall(wezterm.json_parse, body)
    if
      not ok
      or type(request) ~= "table"
      or type(request.expires) ~= "number"
      or type(request.host) ~= "string"
      or type(request.address) ~= "string"
      or type(request.workspace) ~= "string"
      or request.expires < os.time()
    then
      os.remove(path)
      return
    end
    local name = "ssh:" .. request.host
    local domain = wezterm.mux.get_domain(name)
    if not domain then
      os.remove(path)
      gui_window:toast_notification("Agent attention", "No WezTerm domain for " .. request.host)
      return
    end
    if domain:state() == "Detached" then
      attaching = true
      local attached, err = pcall(function()
        domain:attach()
      end)
      attaching = false
      if not attached then
        os.remove(path)
        gui_window:toast_notification("Agent attention", tostring(err))
      end
      return
    end
    local known_workspace
    for _, window in ipairs(wezterm.mux.all_windows()) do
      for _, tab in ipairs(window:tabs()) do
        for _, pane in ipairs(tab:panes()) do
          if pane:get_domain_name() == name then
            local workspace = window:get_workspace()
            if pane:get_user_vars().SYSINIT_PANE_ADDRESS == request.address then
              os.remove(path)
              wezterm.mux.set_active_workspace(workspace)
              pane:activate()
              return
            end
            if workspace == request.workspace then
              known_workspace = workspace
            end
          end
        end
      end
    end
    if known_workspace and wezterm.mux.get_active_workspace() ~= known_workspace then
      -- The attached client fetches user variables when it renders the workspace.
      wezterm.mux.set_active_workspace(known_workspace)
    end
  end)
end
