-- A sesh is a Seshy session: a directory with one worktree per repository.
-- Seshy owns the sesh and its worktrees; Rex owns the session, its tabs,
-- and their layout. The Rex session carries the sesh's name, and each tab
-- the name of a repository.
local SHELL = "com.superlogical.terminal.shell"

-- The app is not started from a shell, so `sy` is named by its full path.
local function sy(...)
  local result, err = rex.exec({ sysinit.sy, ... })
  if not result then
    error("sy: " .. tostring(err))
  elseif not result.ok then
    error("sy " .. table.concat({ ... }, " ") .. ": " .. result.stderr)
  end
  return result.stdout
end

local function tab(label, cwd)
  return {
    window_label = label,
    layout = rex.layout.block({
      flavor = SHELL,
      options = { cwd = cwd, command = sysinit.shell, shell = "none" },
    }),
  }
end

-- An agent may relabel its session after its task, so the sesh a session
-- was opened for is also recorded by session id.
local STATE = os.getenv("HOME") .. "/.local/state/sysinit/rex-seshes.json"

local function opened()
  local file = io.open(STATE, "r")
  local ok, map = pcall(rex.json.decode, file and file:read("*a") or "{}")
  if file then
    file:close()
  end
  return ok and type(map) == "table" and map or {}
end

local function remember(sesh, session_id)
  local map = opened()
  map[sesh] = session_id
  local file = io.open(STATE, "w")
  if file then
    file:write(rex.json.encode(map))
    file:close()
  end
end

-- Returns what `session.select` takes: the session, and for a new one its
-- first tab, because the last tab created is the active one.
local function target(sesh)
  local recorded = opened()[sesh]
  for _, session in ipairs(assert(rex.call("session.list")).sessions or {}) do
    if session.session_id == recorded or session.label == sesh then
      return { session_id = session.session_id }
    end
  end
  local status = rex.json.decode(sy("status", sesh, "--format", "json"))
  local tabs = {}
  for _, repo in ipairs(status.repos or {}) do
    tabs[#tabs + 1] = tab(repo.name, repo.path)
  end
  if #tabs == 0 then
    tabs[1] = tab(sesh, status.path)
  end
  local created = assert(rex.call("session.create", { label = sesh, initial_windows = tabs }))
  remember(sesh, created.session_id)
  return { session_id = created.session_id, window_id = created.initial_windows[1].window_id }
end

-- Only an action may ask a question in the palette or queue a client action,
-- so the key is bound to this action. With `name` it asks nothing, which is
-- how `rex-app sysinit_sesh name=SESH` opens a sesh from a shell.
rex.action({
  name = "sysinit_sesh",
  title = "Open Sesh",
  category = "Session",
  args = { name = "string?" },
  run = function(_, a)
    local seshes = rex.json.decode(sy("list", "--json")) or {}
    table.sort(seshes, function(x, y)
      return x.lastModified > y.lastModified
    end)
    local known, items = {}, {}
    for index, sesh in ipairs(seshes) do
      known[sesh.name] = true
      items[index] = { id = sesh.name, icon = "folder", detail = sesh.repoCount .. " repos" }
    end
    local choice = a.name
      or rex.ui.pick({
        title = "Open sesh",
        placeholder = "Sesh, or a name for a new one",
        items = items,
        allow_other = true,
      })
    -- Typed text comes back as a table, so it cannot be mistaken for an id.
    if type(choice) == "table" then
      choice = choice.text:match("^%s*(.-)%s*$")
    end
    if not choice or choice == "" then
      return
    end
    if not known[choice] then
      sy("new", choice, "--empty")
    end
    rex.client.queue("session.select", target(choice))
  end,
})
