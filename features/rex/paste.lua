-- cmd+v carries a copied image to the machine the pane's program runs on, and
-- types its path there. Rex does this itself for a pane on this Mac and for
-- one on another Rex server, so the key only steps in for a program reached
-- with ssh inside a local pane, where Rex's path would name a file on the
-- Mac. sysinit_send_file does the same for any file, on all three.
local TERMINAL = "com.superlogical.terminal"
local STAGE = (os.getenv("TMPDIR") or "/tmp"):gsub("/+$", "") .. "/sysinit-paste"

local function run(argv, timeout)
  local result = rex.exec(argv, { timeout = timeout or 5 })
  return result and result.ok and (result.stdout:gsub("%s+$", "")) or nil
end

-- ssh options that take a value. scp takes the ones in the second list under
-- the same letter, and the port as -P.
local VALUED, SHARED = "BbcDEeFIiJLlmOopQRSWw", "FiJo"

-- The scp options and host of a plain `ssh [options] host`. Rex reports no
-- arguments, so they come from ps. Anything else, such as joined flags or a
-- remote command, returns nil.
local function ssh_target(pid)
  local words = {}
  for word in (run({ "ps", "-o", "args=", "-p", tostring(pid) }) or ""):gmatch("%S+") do
    words[#words + 1] = word
  end
  local options, host, user = {}, nil, nil
  local index = 2
  while index <= #words do
    local word = words[index]
    local flag = word:match("^%-(%w)$")
    if not flag then
      if host or word:sub(1, 1) == "-" then
        return nil
      end
      host = word
    elseif VALUED:find(flag, 1, true) then
      index = index + 1
      if flag == "l" then
        user = words[index]
      elseif flag == "p" or SHARED:find(flag, 1, true) then
        options[#options + 1] = flag == "p" and "-P" or word
        options[#options + 1] = words[index]
      end
    end
    index = index + 1
  end
  return host and options, user and (user .. "@" .. host) or host
end

local function scp(options, host)
  return function(path, dest)
    local argv = { "scp", "-q", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5" }
    for _, option in ipairs(options) do
      argv[#argv + 1] = option
    end
    argv[#argv + 1] = path
    argv[#argv + 1] = host .. ":" .. dest
    return argv
  end
end

-- The commands that copy path to dest on the machine the pane's program runs
-- on, tried in order, and whether that machine is reached with ssh inside the
-- pane. Nil when the machine is this Mac.
local function copiers(ctx)
  if ctx.server then
    -- The CLI can't reach a host the app knows only by its tailnet name, so
    -- scp follows; home.nix labels each host with its ssh name.
    local cp = function(path, dest)
      return { sysinit.rex, "-S", ctx.server, "cp", path, ":" .. dest }
    end
    return { cp, scp({}, ctx.server) }
  end
  local ok, result = pcall(rex.block.call, TERMINAL, "process", { block_id = ctx.block_id })
  local program = ok and type(result) == "table" and result.foreground
  if not (program and program.name == "ssh") then
    return nil
  end
  local options, host = ssh_target(program.pid)
  return options and { scp(options, host) }, options ~= nil
end

-- Copies path where the pane's program can read it and pastes the path there,
-- quoted for a shell when it needs to be. Returns the path, or nil when the
-- copy or the paste failed.
local function send(ctx, path, copies)
  if copies then
    local name = path:match("[^/]+$"):gsub("[^%w%._-]", "_")
    local dest = "/tmp/sysinit-paste-" .. os.time() .. "-" .. name
    local copied = false
    for _, copy in ipairs(copies) do
      copied = copied or run(copy(path, dest), 12) ~= nil
    end
    if not copied then
      return nil
    end
    path = dest
  end
  local text = path:find("[^%w%._/+:@-]") and ("'" .. path:gsub("'", "'\\''") .. "'") or path
  local api = ctx.server and rex.server(ctx.server) or rex
  local pasted = api.call("block.event", {
    session_id = ctx.session_id,
    block_id = ctx.block_id,
    event = { type = "paste", payload = { text = text .. " " } },
  })
  return pasted and path or nil
end

-- The clipboard's image, saved as a PNG that is deleted a day later. Nil for
-- anything else, which costs one failed pngpaste. A file copied in Finder is
-- not looked up: asking for it takes osascript a third of a second, on every
-- paste of text.
local function clipboard_image()
  if not sysinit.pngpaste then
    return nil
  end
  run({ "mkdir", "-p", "-m", "700", STAGE })
  local image = STAGE .. "/" .. os.date("%Y%m%d-%H%M%S") .. ".png"
  if not run({ sysinit.pngpaste, image }) then
    return nil
  end
  run({ "find", STAGE, "-type", "f", "-mtime", "+1", "-delete" })
  return image
end

rex.action({
  name = "sysinit_send_file",
  title = "Send File to Pane and Type Its Path",
  category = "Pane",
  args = { path = "string" },
  run = function(ctx, a)
    local path = send(ctx, a.path, (copiers(ctx)))
    if not path then
      error("could not send " .. a.path .. " to the pane", 0)
    end
    return { path = path }
  end,
})

rex.action({
  name = "sysinit_paste",
  title = "Paste, Sending Files Over ssh",
  category = "Pane",
  run = function(ctx)
    local copies, over_ssh = copiers(ctx)
    local file = over_ssh and clipboard_image()
    if not (file and send(ctx, file, copies)) then
      rex.client.queue("pane.paste")
    end
  end,
})
