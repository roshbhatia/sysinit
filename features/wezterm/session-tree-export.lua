local wezterm = require("wezterm")
local tree = require("session_tree.session_tree")
local actions = require("session_tree.actions")
local badges = require("session_tree.adapters").badges
local options = require("session_tree.options")

local function rows_for_tree(workspaces)
  local rows = {}
  local function add(id, label, text, detail, target)
    rows[#rows + 1] = {
      id = id,
      kind = "terminal-target",
      label = label,
      text = text,
      detail = detail,
      target = target,
    }
  end
  for _, workspace in ipairs(workspaces) do
    if not workspace.dormant and options.workspace_visible(workspace.name) then
      local name = workspace.name
      local display = workspace.display_name or name
      add("ws:" .. name, "WezTerm Workspace", display, workspace.status or "", { workspace = name })
      for _, tab in ipairs(workspace.tabs) do
        local tab_ref = tostring(tab.index)
        if workspace.window_count > 1 then
          tab_ref = "w" .. tab.window_index .. ":" .. tab_ref
        end
        local tab_title = "[" .. tab_ref .. "] " .. tab.title
        local tab_target = { workspace = name, tab_id = tab.tab_id }
        add(
          "tab:" .. tab.tab_id,
          "WezTerm Tab",
          display .. " / " .. tab_title,
          tab.domain or "",
          tab_target
        )
        for _, pane in ipairs(tab.panes) do
          local context = { tab_title }
          for _, value in ipairs({ pane.domain or "", pane.cwd or "", pane.status or "" }) do
            if value ~= "" then
              context[#context + 1] = value
            end
          end
          local text = display
            .. " / "
            .. badges.name(pane.pane_id)
            .. " / "
            .. (pane.is_floating and "[F] " or "")
            .. pane.title
          if pane.subject then
            text = pane.subject .. " · " .. (pane.status or pane.agent)
            context[#context + 1] = display .. " / " .. pane.agent
          end
          add(
            "pane:" .. pane.pane_id,
            "WezTerm Pane",
            text,
            table.concat(context, " · "),
            { workspace = name, tab_id = tab.tab_id, pane_id = pane.pane_id }
          )
        end
      end
    end
  end
  return rows
end

local function focus_target(window, pane, target)
  if type(target.workspace) ~= "string" or not options.workspace_visible(target.workspace) then
    return
  end
  if target.tab_id == nil then
    for _, name in ipairs(wezterm.mux.get_workspace_names()) do
      if name == target.workspace then
        actions.switch_to_workspace(window, pane, name)
        return
      end
    end
  elseif type(target.tab_id) == "number" then
    local tab = wezterm.mux.get_tab(target.tab_id)
    local owner = tab and tab:window()
    if owner and owner:get_workspace() == target.workspace then
      local selected
      if target.pane_id == nil then
        selected = tab:active_pane()
      elseif type(target.pane_id) == "number" then
        selected = wezterm.mux.get_pane(target.pane_id)
        local selected_tab = selected and selected:tab()
        if not selected_tab or selected_tab:tab_id() ~= target.tab_id then
          return
        end
      end
      if selected then
        actions.activate_agent_pane(
          window,
          pane,
          { workspace = target.workspace, pane_id = selected:pane_id() }
        )
      end
    end
  end
end

return function(state_dir)
  local snapshot = state_dir .. "/session-tree.json"
  local request = state_dir .. "/session-tree-focus.json"
  local published_at = 0
  local deck_loaded, deck = require("sysinit.pkg.plugin_loader").load("agent-deck")

  wezterm.on("update-status", function(window, pane)
    local now = os.time()
    local file = io.open(request, "r")
    if file then
      local body = file:read("*a")
      file:close()
      os.remove(request)
      local ok, focus = pcall(wezterm.json_parse, body)
      if
        ok
        and type(focus) == "table"
        and type(focus.expires) == "number"
        and focus.expires >= now
        and type(focus.target) == "table"
      then
        focus_target(window, pane, focus.target)
      end
    end

    if now - published_at >= 3 then
      published_at = now
      local states = deck_loaded and deck.get_all_agent_states() or {}
      local rows = rows_for_tree(tree.build(states).workspaces)
      local output = io.open(snapshot .. ".tmp", "w")
      if output then
        local written = output:write(wezterm.json_encode({ at = now, rows = rows }))
        if output:close() and written then
          os.rename(snapshot .. ".tmp", snapshot)
        end
      end
    end
  end)
end
