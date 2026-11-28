local wezterm = require("wezterm")
local M = {}

local local_domains = { ["local"] = true, unix = true, TermWizTerminalDomain = true }

function M.configure_mouse(config)
  for _, binding in ipairs(config.mouse_bindings) do
    if binding.mods == "SUPER" and binding.mouse_reporting then
      local down, up = binding.event.Down, binding.event.Up
      -- WezTerm can reset a mouse-reporting pane's viewport between press and release.
      if down and down.button == "Left" and down.streak == 1 then
        binding.action = wezterm.action.OpenLinkAtMouseCursor
      elseif up and up.button == "Left" and up.streak == 1 then
        binding.action = wezterm.action.Nop
      end
    end
  end
end

function M.configure_hyperlinks(config)
  table.insert(config.hyperlink_rules, 1, {
    regex = [[(review://changes/(?:[A-Za-z0-9._~%-]+/){1,2}[0-9a-f]{16}(?:\?turn=[0-9a-f]{16})?)(?![A-Za-z0-9._~%/?=-])]],
    format = "$1",
  })
end

local function parse_file(uri)
  local ok, url = pcall(wezterm.url.parse, uri)
  if not ok or not url.file_path then
    return nil
  end
  local host = (url.host or ""):lower()
  if host == "" or host == "localhost" or host == wezterm.hostname():lower() then
    return url
  end
end

local function source_position(pane, reference, home)
  local name, line, column = reference:match("^(.*):(%d+):(%d+)$")
  if not name then
    name, line = reference:match("^(.*):(%d+)$")
  end
  local path = name or reference
  if path:sub(1, 2) == "~/" then
    path = home .. path:sub(2)
  elseif path:sub(1, 1) ~= "/" then
    local cwd = pane:get_current_working_dir()
    if not cwd or not cwd.file_path then
      return nil
    end
    path = cwd.file_path .. "/" .. path
  end
  return path, line, column
end

function M.setup(options)
  local persistent_hosts = {}
  for _, host in ipairs(options.persistentHosts or {}) do
    persistent_hosts[host] = true
  end

  local worktree_review
  for _, shortcut in ipairs(options.shortcuts) do
    if shortcut.provider == "nvim" and shortcut.name == "review" then
      worktree_review = shortcut
    end
  end

  local function run(window, title, command)
    local args = { "/usr/bin/env", "PATH=" .. options.path }
    for _, arg in ipairs(command) do
      args[#args + 1] = arg
    end
    local ok, output, err = wezterm.run_child_process(args)
    if ok then
      return output
    end
    local message = err and err ~= "" and err or "Command failed"
    wezterm.log_error(title .. ": " .. message)
    window:toast_notification(title, message, nil, 4000)
  end

  local function can_review(window, pane)
    local domain = pane:get_domain_name()
    local host = domain:match("^ssh:(.+)$")
    if domain == "unix" or persistent_hosts[host] then
      local address = pane:get_user_vars().SYSINIT_PANE_ADDRESS
      local mux = address and address:match("^pane:([0-9a-f]+):%d+$")
      if mux and #mux == 64 then
        return true, host, address
      end
      window:toast_notification(
        "Review changes",
        "Publish the pane with ty pane publish",
        nil,
        4000
      )
      return false
    end
    if local_domains[domain] then
      return true
    end
    window:toast_notification("Review changes", "Run agent-diff in the remote shell", nil, 4000)
    return false
  end

  local function launch(window, title, command)
    local ok, err = pcall(wezterm.background_child_process, command)
    if not ok then
      wezterm.log_error(title .. ": " .. tostring(err))
      window:toast_notification(title, tostring(err), nil, 4000)
    end
  end

  local function dispatch_review(window, title, host, request)
    request.fullscreen = window:get_dimensions().is_full_screen
    local encoded = wezterm.json_encode(request):gsub(".", function(char)
      return ("%02x"):format(char:byte())
    end)
    if not host then
      launch(window, title, {
        "/usr/bin/env",
        "PATH=" .. options.path,
        options.bin .. "/agent-review-link",
        "--dispatch",
        encoded,
      })
      return
    end
    launch(window, title, {
      options.ssh,
      "-o",
      "BatchMode=yes",
      "-o",
      "ConnectTimeout=5",
      "--",
      host,
      "agent-review-link",
      "--dispatch",
      encoded,
    })
  end

  local function open_review(window, pane, entry, directory, args, path)
    local command = {
      "/usr/bin/env",
      "PATH=" .. options.path,
      options.bin .. "/ty",
      "shortcut",
      entry.provider,
      entry.name,
      entry.paneFlag .. "=" .. pane:pane_id(),
      "--cwd=" .. directory,
    }
    for _, arg in ipairs(args) do
      command[#command + 1] = arg
    end
    if window:get_dimensions().is_full_screen then
      command[#command + 1] = "--fullscreen"
    end
    if path then
      command[#command + 1] = "--"
      command[#command + 1] = path
    end
    launch(window, entry.title, command)
  end

  wezterm.on("open-uri", function(window, pane, uri)
    local legacy_id = uri:match("^review://([0-9a-f]+)$")
    if
      uri:match("^review://changes/")
      or uri:match("^review://worktree/")
      or (legacy_id and #legacy_id == 16)
    then
      local allowed, host, address = can_review(window, pane)
      if not allowed then
        return false
      end
      if address then
        dispatch_review(window, "Review changes", host, { address = address, uri = uri })
        return false
      end
      local resolved = run(
        window,
        "Review changes",
        { options.bin .. "/agent-review-link", "--resolve", uri, "--json" }
      )
      if resolved and worktree_review then
        local target = wezterm.json_parse(resolved)
        local args = target.turn and { "--turn=" .. target.turn } or {}
        open_review(window, pane, worktree_review, target.directory, args)
      end
      return false
    end

    local reference = uri:match("^sysinit%-file:(.+)$")
    local file_link = uri:match("^file:")
    if not reference and not file_link then
      return
    end
    if not local_domains[pane:get_domain_name()] then
      if reference then
        return false
      end
      return
    end

    local path, line, column
    if file_link then
      local url = parse_file(uri)
      if not url then
        return
      end
      path = url.file_path
      line, column = (url.fragment or ""):match("^L?(%d+)[:C](%d+)$")
      line = line or (url.fragment or ""):match("^L?(%d+)")
    else
      path, line, column = source_position(pane, reference, options.home)
      if not path then
        return false
      end
    end

    local ok, output = wezterm.run_child_process({ options.file, "-Lb", "--mime-type", "--", path })
    local mime = ok and output:match("^([^%s]+)") or ""
    if
      line
      or mime:match("^text/")
      or mime:match("[/+]json$")
      or mime:match("[/+]xml$")
      or mime == "application/javascript"
      or mime == "inode/x-empty"
      or mime == "application/x-empty"
    then
      local command = {
        options.bin .. "/ty",
        "pane",
        "spawn",
        tostring(pane:pane_id()),
        "--direction",
        "left",
        "--percent",
        "45",
        "--cwd",
        path:match("^(.+)/[^/]+$") or "/",
        "--",
        options.bin .. "/nvim",
      }
      local row = math.tointeger(line)
      if row then
        command[#command + 1] = ("+call cursor(%d,%d)"):format(row, math.tointeger(column) or 1)
      end
      command[#command + 1] = "--"
      command[#command + 1] = path
      run(window, "Open source", command)
    else
      wezterm.open_with(path)
    end
    return false
  end)

  local palette = {}
  for _, entry in ipairs(options.shortcuts) do
    if entry.paneFlag then
      palette[#palette + 1] = {
        brief = entry.title,
        action = wezterm.action_callback(function(window, pane)
          local allowed, host, address = can_review(window, pane)
          if not allowed then
            return
          end
          local cwd = pane:get_current_working_dir()
          if not cwd or not cwd.file_path then
            window:toast_notification(
              entry.title,
              "The focused pane has no working directory",
              nil,
              4000
            )
            return
          end
          local function open_shortcut(current_window, path)
            if address then
              dispatch_review(current_window, entry.title, host, {
                address = address,
                provider = entry.provider,
                name = entry.name,
                paneFlag = entry.paneFlag,
                cwd = cwd.file_path,
                path = path,
              })
            else
              if path and path:sub(1, 2) == "~/" then
                path = options.home .. path:sub(2)
              elseif path and path:sub(1, 1) ~= "/" then
                path = cwd.file_path .. "/" .. path
              end
              open_review(current_window, pane, entry, cwd.file_path, {}, path)
            end
          end
          if not entry.pathPrompt then
            open_shortcut(window)
            return
          end
          window:perform_action(
            wezterm.action.PromptInputLine({
              description = entry.pathPrompt,
              action = wezterm.action_callback(function(current_window, _, path)
                if not path or path == "" then
                  return
                end
                open_shortcut(current_window, path)
              end),
            }),
            pane
          )
        end),
      }
    end
  end
  return palette
end

return M
