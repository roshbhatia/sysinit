local wezterm = require("wezterm")
local act = wezterm.action

return function(config)
  local keys = { { key = "Escape", action = act.PopKeyTable } }
  for key, direction in pairs({ h = "Left", j = "Down", k = "Up", l = "Right" }) do
    keys[#keys + 1] = { key = key, action = act.AdjustPaneSize({ direction, 3 }) }
  end
  local tables = config.key_tables
  tables.resize_mode = keys
  config.key_tables = tables
  local loaded, tabline = require("sysinit.pkg.plugin_loader").load("tabline")
  if loaded then
    local theme = tabline.get_theme()
    theme.resize_mode = theme.copy_mode
  end
end
