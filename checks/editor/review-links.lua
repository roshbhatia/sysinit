local router, review_uri, root, file_uri, turn = table.unpack(arg)
local handler, routed, notice, default_path, prompt
local domain = "local"
local fullscreen = false
local remote_address
local request

package.loaded.wezterm = {
  action = {
    OpenLinkAtMouseCursor = "open",
    Nop = "nop",
    PromptInputLine = function(options)
      return options
    end,
  },
  action_callback = function(callback)
    return callback
  end,
  on = function(event, callback)
    assert(event == "open-uri")
    handler = callback
  end,
  hostname = function()
    return "host"
  end,
  log_error = function() end,
  url = {
    parse = function(uri)
      local host, path = uri:match("^file://([^/]*)(/[^#]*)")
      return {
        host = host,
        file_path = path and path:gsub("%%(%x%x)", function(hex)
          return string.char(tonumber(hex, 16))
        end),
        fragment = uri:match("#(.+)$"),
      }
    end,
  },
  background_child_process = function(args)
    routed = args
  end,
  json_parse = function(output)
    assert(output == "resolved review fixture")
    return { directory = root, turn = turn }
  end,
  json_encode = function(value)
    request = value
    return "{}"
  end,
  run_child_process = function(args)
    if args[1] == "/bin/file" then
      return true, args[#args]:match("%.png$") and "image/png" or "text/plain"
    end
    if args[3] == "/profile/bin/agent-review-link" then
      assert(args[4] == "--resolve" and args[6] == "--json")
      if args[5] == review_uri then
        return true, "resolved review fixture", ""
      end
      return false, "", "Invalid review link"
    end
    assert(args[4] ~= "shortcut", "review launch must be asynchronous")
    routed = args
    return true, "", ""
  end,
  open_with = function(path)
    default_path = path
  end,
}

local window = {
  get_dimensions = function()
    return { is_full_screen = fullscreen }
  end,
  toast_notification = function(_, _, message)
    notice = message
  end,
  perform_action = function(_, action)
    prompt = action
  end,
}
local pane = {
  pane_id = function()
    return 42
  end,
  get_domain_name = function()
    return domain
  end,
  get_user_vars = function()
    return { SYSINIT_PANE_ADDRESS = remote_address }
  end,
  get_current_working_dir = function()
    return { file_path = root }
  end,
}

local links = dofile(router)
local function click(event, mouse_reporting, action)
  return {
    event = { [event] = { streak = 1, button = "Left" } },
    mods = "SUPER",
    mouse_reporting = mouse_reporting,
    action = action,
  }
end

local captured_down = click("Down", true, "nop")
local captured_up = click("Up", true, "open")
local normal_up = click("Up", false, "open")
links.configure_mouse({ mouse_bindings = { captured_down, captured_up, normal_up } })
assert(captured_down.action == "open")
assert(captured_up.action == "nop")
assert(normal_up.action == "open")

local palette = links.setup({
  bin = "/profile/bin",
  home = "/home/test",
  file = "/bin/file",
  path = "/profile/bin",
  ssh = "/bin/ssh",
  persistentHosts = { "arrakis" },
  shortcuts = {
    { provider = "nvim", name = "review", title = "Open Worktree Review", paneFlag = "--pane-id" },
    { provider = "leaf", name = "review", title = "Review Changes in Leaf", paneFlag = "--pane" },
    {
      provider = "leaf",
      name = "plan",
      title = "Review Plan in Leaf",
      paneFlag = "--pane",
      pathPrompt = "Path to the plan",
    },
    { provider = "fixture", name = "cli", title = "CLI only" },
  },
})
assert(handler(window, pane, review_uri) == false)
assert(routed[3] == "/profile/bin/ty" and routed[4] == "shortcut")
assert(routed[5] == "nvim" and routed[6] == "review")
assert(routed[7] == "--pane-id=42")
assert(routed[8] == "--cwd=" .. root)
assert(routed[9] == (turn and "--turn=" .. turn or nil))
fullscreen = true
assert(handler(window, pane, review_uri) == false)
assert(routed[#routed] == "--fullscreen")

local config = { hyperlink_rules = {} }
links.configure_hyperlinks(config)
assert(config.hyperlink_rules[1].format == "$1")
assert(#palette == 3)
assert(palette[1].brief == "Open Worktree Review")
routed = nil
palette[1].action(window, pane)
local palette_route = assert(routed)
assert(palette_route[5] == "nvim" and palette_route[6] == "review")
assert(palette_route[7] == "--pane-id=42")
assert(palette_route[8] == "--cwd=" .. root)
assert(palette_route[9] == "--fullscreen")

palette[2].action(window, pane)
local leaf_review = assert(routed)
assert(leaf_review[5] == "leaf" and leaf_review[6] == "review" and leaf_review[7] == "--pane=42")

routed = nil
palette[3].action(window, pane)
assert(prompt.description == "Path to the plan")
prompt.action(window, pane, nil)
assert(routed == nil)
prompt.action(window, pane, "a plan.md")
local leaf_plan = assert(routed)
assert(leaf_plan[5] == "leaf" and leaf_plan[6] == "plan" and leaf_plan[7] == "--pane=42")
assert(leaf_plan[9] == "--fullscreen" and leaf_plan[10] == "--")
assert(leaf_plan[11] == root .. "/a plan.md")
fullscreen = false

routed = nil
assert(handler(window, pane, "review://worktree/0000000000000000") == false)
assert(handler(window, pane, "review://other/path") == nil)
assert(routed == nil)
domain = "remote"
assert(handler(window, pane, review_uri) == false)
assert(routed == nil and notice:find("remote shell", 1, true))
domain = "ssh:arrakis"
assert(handler(window, pane, review_uri) == false)
assert(routed == nil and notice:find("ty pane publish", 1, true))
remote_address = "pane:" .. string.rep("a", 64) .. ":17"
assert(handler(window, pane, review_uri) == false)
local remote = assert(routed)
assert(remote[1] == "/bin/ssh" and remote[7] == "arrakis")
assert(remote[8] == "agent-review-link" and remote[9] == "--dispatch" and remote[10] == "7b7d")
assert(request.address == remote_address and request.uri == review_uri)
palette[3].action(window, pane)
prompt.action(window, pane, "~/remote plan.md")
assert(request.provider == "leaf" and request.name == "plan" and request.path == "~/remote plan.md")
domain = "unix"
assert(handler(window, pane, review_uri) == false)
local native = assert(routed)
assert(
  native[3] == "/profile/bin/agent-review-link"
    and native[4] == "--dispatch"
    and native[5] == "7b7d"
)
assert(request.address == remote_address and request.uri == review_uri)
domain = "local"

assert(handler(window, pane, file_uri .. "/file.nu#L10") == false)
local source = assert(routed)
assert(source[3] == "/profile/bin/ty")
assert(source[#source - 3] == "/profile/bin/nvim")
assert(source[#source - 2] == "+call cursor(10,1)")
assert(source[#source] == root .. "/file.nu")
assert(handler(window, pane, "sysinit-file:src/main.nu:2:3") == false)
source = assert(routed)
assert(source[#source - 2] == "+call cursor(2,3)")
assert(source[#source] == root .. "/src/main.nu")
assert(handler(window, pane, file_uri .. "/image.png") == false)
assert(default_path == root .. "/image.png")
assert(handler(window, pane, "https://example.com") == nil)
