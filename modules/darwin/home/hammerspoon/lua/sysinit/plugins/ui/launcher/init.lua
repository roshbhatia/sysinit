local M = {}
local json = require("sysinit.pkg.utils.json_loader")

function M.setup()
  local loaded = rawget(_G, "spoon") or {}
  local palette = loaded.CommandPalette or hs.loadSpoon("CommandPalette")
  if not palette then
    hs.alert.show("CommandPalette could not load; check the Hammerspoon console")
    return
  end
  local config = json.load_json_file(json.get_config_path("launcher_config.json")) or {}
  local terminal_state = (config.weztermStateDir or (os.getenv("HOME") .. "/.local/state/wezterm"))
    .. "/"
  config.theme = json.load_json_file(json.get_config_path("theme_config.json"))
  config.screenshots = require("sysinit.plugins.ui.screenshots")
  config.terminalRows = function()
    local snapshot = json.load_json_file(terminal_state .. "session-tree.json")
    if not snapshot or type(snapshot.at) ~= "number" or os.time() - snapshot.at > 15 then
      return {}
    end
    return snapshot.rows or {}
  end
  config.activateTerminalRow = function(row)
    local app = hs.application.get("com.github.wez.wezterm")
    local path = terminal_state .. "session-tree-focus.json"
    local request = { target = row.target, expires = os.time() + 5 }
    if
      not app
      or not hs.json.write(request, path .. ".tmp", false, true)
      or not os.rename(path .. ".tmp", path)
    then
      hs.alert.show("Could not focus the WezTerm target")
      return
    end
    app:activate()
  end
  palette:stop():configure(config):bindHotkeys({ toggle = { { "cmd" }, "space" } }):start()
end

return M
