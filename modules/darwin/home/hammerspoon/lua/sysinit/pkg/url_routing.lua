local M = {}
local json = require("sysinit.pkg.utils.json_loader")
local tasks = {}
local browsers = {
  ["org.mozilla.firefox"] = true,
  ["org.mozilla.firefoxdeveloperedition"] = true,
  ["org.mozilla.nightly"] = true,
  ["com.google.Chrome"] = true,
  ["com.google.Chrome.beta"] = true,
  ["com.google.Chrome.dev"] = true,
  ["com.google.Chrome.canary"] = true,
  ["com.apple.Safari"] = true,
  ["com.apple.SafariTechnologyPreview"] = true,
}

local function report(message)
  hs.printf("URL routing: %s", message)
  hs.alert.show("URL routing: " .. message)
end

local function run(binary, args, callback)
  local task, timer
  local timedOut = false
  task = hs.task.new(binary, function(code, stdout, stderr)
    if timer then
      timer:stop()
    end
    tasks[task] = nil
    task:setCallback(nil)
    if not timedOut then
      callback(code, stdout, stderr)
    end
  end, args)
  if not task then
    report("Cannot create task: " .. binary)
    return
  end
  tasks[task] = true
  if not task:start() then
    tasks[task] = nil
    task:setCallback(nil)
    report("Cannot start task: " .. binary)
    return
  end
  timer = hs.timer.doAfter(15, function()
    timedOut = true
    task:terminate()
    report("Command timed out: " .. binary)
  end)
end

---@param suffix string
---@return boolean
local function carries(suffix)
  return suffix == "" or suffix:match("^[/#?]") ~= nil
end

local routes = {
  {
    kind = "pull",
    match = function(path)
      local owner, repo, number, suffix = path:match("^/([%w%-]+)/([%w_.%-]+)/pull/([1-9]%d*)(.*)$")
      if not owner or not carries(suffix) then
        return nil
      end
      return "https://github.com/" .. owner .. "/" .. repo .. "/pull/" .. number,
        owner .. "/" .. repo .. "#" .. number
    end,
  },
  {
    kind = "actions",
    match = function(path)
      local owner, repo, id, suffix =
        path:match("^/([%w%-]+)/([%w_.%-]+)/actions/runs/([1-9]%d*)(.*)$")
      if not owner or not carries(suffix) then
        return nil
      end
      return "https://github.com/" .. owner .. "/" .. repo .. "/actions/runs/" .. id,
        owner .. "/" .. repo .. " run " .. id
    end,
  },
}

---@param url string
---@return table|nil
function M.route(url)
  if type(url) ~= "string" then
    return nil
  end
  local scheme, authority, path = url:match("^([%a]+)://([^/]+)(/.*)$")
  if not scheme or (scheme:lower() ~= "https" and scheme:lower() ~= "http") then
    return nil
  end
  if authority:lower() ~= "github.com" then
    return nil
  end
  for _, route in ipairs(routes) do
    local canonical, label = route.match(path)
    if canonical then
      return { kind = route.kind, url = canonical, label = label }
    end
  end
  return nil
end

local function openBrowser(url, bundle)
  if not hs.urlevent.openURLWithBundle(url, bundle) then
    report("Cannot open browser: " .. bundle)
  end
end

local function spawnReview(config, command, url, app, client)
  local placement = { "--pane-id", tostring(client.focused_pane_id) }
  if not client.focused_pane_id then
    if app:mainWindow() then
      report("WezTerm has no focused pane for this review")
      return
    end
    placement = { "--new-window", "--workspace", client.workspace }
  end
  local args = { "cli", "--no-auto-start", "spawn", table.unpack(placement) }
  local program = { "--domain-name", "local", "--cwd", config.home, "--", command, url }
  table.move(program, 1, #program, #args + 1, args)
  run(config.wezterm, args, function(code, _, stderr)
    if code ~= 0 then
      report("Cannot open review in WezTerm: " .. stderr)
      return
    end
    app:activate()
  end)
end

local function launch(config, command, url)
  local guis = hs.application.applicationsForBundleID("com.github.wez.wezterm")
  if #guis == 0 then
    run("/usr/bin/open", {
      "-a",
      config.weztermApp,
      "--args",
      "start",
      "--domain",
      "local",
      "--cwd",
      config.home,
      "--",
      command,
      url,
    }, function(code, _, stderr)
      if code ~= 0 then
        report("Cannot start WezTerm: " .. stderr)
      end
    end)
    return
  end

  -- The published GUI socket identifies which running copy owns the target pane.
  run(
    config.wezterm,
    { "cli", "--no-auto-start", "list-clients", "--format", "json" },
    function(code, stdout, stderr)
      if code ~= 0 then
        report("Cannot query WezTerm: " .. stderr)
        return
      end
      local ok, clients = pcall(hs.json.decode, stdout)
      if ok and type(clients) == "table" then
        for _, client in ipairs(clients) do
          for _, app in ipairs(guis) do
            if app:pid() == client.pid then
              spawnReview(config, command, url, app, client)
              return
            end
          end
        end
      end
      report("Cannot identify the running WezTerm GUI")
    end
  )
end

local function dispatch(config, target, url)
  url = target.url or url
  if target.bundle then
    openBrowser(url, target.bundle)
  else
    launch(config, target.command, url)
  end
end

local function choose(config, route, targets)
  local settings = (config.routes or {})[route.kind] or {}
  if #targets == 0 then
    report("No target is configured for a " .. route.kind .. " link")
    return
  end
  if #targets == 1 and route.kind ~= "pull" then
    dispatch(config, targets[1], route.url)
    return
  end
  local verb = settings.verb or "Open"
  local rows = {}
  for index, target in ipairs(targets) do
    rows[index] = {
      text = target.name,
      detail = target.detail or "",
      label = verb,
      glyph = "command",
      target = index,
    }
  end
  if route.kind == "pull" then
    rows[#rows + 1] = {
      text = "Copy to clipboard",
      detail = route.url,
      label = "Copy",
      glyph = "clipboard",
      copyURL = true,
    }
  end
  local spec = {
    placeholder = route.label,
    verb = verb,
    rows = rows,
    showStatus = false,
    historyKey = "github." .. route.kind,
  }
  local loaded = rawget(_G, "spoon") or {}
  local palette = loaded.CommandPalette or hs.loadSpoon("CommandPalette")
  local ok = palette ~= nil
    and pcall(function()
      palette:pick(spec, function(row)
        if row and row.copyURL then
          if not hs.pasteboard.setContents(route.url) then
            report("Cannot copy PR URL to clipboard")
          end
        elseif row then
          dispatch(config, targets[row.target], route.url)
        end
      end)
    end)
  if not ok then
    report("Cannot open the " .. route.kind .. " picker")
    dispatch(config, targets[1], route.url)
  end
end

local function resolve(config, route)
  local settings = (config.routes or {})[route.kind] or {}
  local args = { "resolve", config.providerDirectory, route.kind, route.url }
  for _, name in ipairs(settings.providers or {}) do
    args[#args + 1] = name
  end
  run(config.resolver, args, function(code, stdout, stderr)
    if code ~= 0 then
      report("Cannot resolve URL providers: " .. stderr)
      return
    end
    local ok, targets = pcall(hs.json.decode, stdout)
    if not ok or type(targets) ~= "table" then
      report("URL providers returned invalid JSON")
      return
    end
    choose(config, route, targets)
  end)
end

function M.setup(config)
  config = config or json.load_json_file(json.get_config_path("url_routing.json"))
  if not config then
    return
  end
  hs.urlevent.httpCallback = function(_, _, _, url, senderPID)
    local sender
    if type(senderPID) == "number" and senderPID > 0 then
      for _, app in ipairs(hs.application.runningApplications()) do
        if app:pid() == senderPID then
          sender = app:bundleID()
          break
        end
      end
    end
    if browsers[sender] then
      openBrowser(url, sender)
      return
    end
    local route = config.enable and M.route(url)
    if route then
      resolve(config, route)
    else
      openBrowser(url, config.browser)
    end
  end
  local handler = hs.urlevent.getDefaultHandler("https")
  if config.enable and handler ~= "org.hammerspoon.Hammerspoon" then
    hs.urlevent.setDefaultHandler("https")
  elseif not config.enable and handler == "org.hammerspoon.Hammerspoon" then
    hs.urlevent.setDefaultHandler("https", config.browser)
  end
end

return M
