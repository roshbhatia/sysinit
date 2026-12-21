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

-- Opens a sesh by name without asking, which is how
-- `rex-app sysinit_sesh name=SESH` opens one from a shell.
local function open_sesh(name)
  local known = false
  for _, sesh in ipairs(rex.json.decode(sy("list", "--json")) or {}) do
    known = known or sesh.name == name
  end
  if not known then
    sy("new", name, "--empty")
  end
  return target(name)
end

-- A provider feeds the New Session picker. `rows` lists what it can open and
-- `open` returns what `session.select` takes. Another source of sessions,
-- such as a remote host, is one more entry here.
local providers = {
  rex = {
    title = "Rex session",
    rows = function()
      return {}
    end,
    open = function(name)
      local home = os.getenv("HOME")
      local created =
        assert(rex.call("session.create", { label = name, initial_windows = { tab(name, home) } }))
      return { session_id = created.session_id }
    end,
  },
  sesh = {
    title = "Seshy sesh",
    rows = function()
      local seshes = rex.json.decode(sy("list", "--json")) or {}
      table.sort(seshes, function(x, y)
        return x.lastModified > y.lastModified
      end)
      local rows = {}
      for index, sesh in ipairs(seshes) do
        rows[index] = { name = sesh.name, detail = sesh.repoCount .. " repos", icon = "folder" }
      end
      return rows
    end,
    open = open_sesh,
  },
}
local ORDER = { "rex", "sesh" }

-- Only an action may ask a question in the palette or queue a client action,
-- so the keys are bound to these actions.
rex.action({
  name = "sysinit_sesh",
  title = "Open Sesh",
  category = "Session",
  args = { name = "string" },
  run = function(_, a)
    rex.client.queue("session.select", open_sesh(a.name))
  end,
})

rex.action({
  name = "sysinit_new_session",
  title = "New Session",
  category = "Session",
  run = function()
    local items = { { id = "rex\0", title = "Empty session", icon = "terminal", detail = "Rex" } }
    for _, key in ipairs(ORDER) do
      for _, row in ipairs(providers[key].rows()) do
        items[#items + 1] =
          { id = key .. "\0" .. row.name, title = row.name, icon = row.icon, detail = row.detail }
      end
    end
    local choice = rex.ui.pick({
      title = "New session",
      placeholder = "Pick one, or type a name for a new one",
      items = items,
      allow_other = true,
    })
    if not choice then
      return
    end
    local key, name
    if type(choice) == "table" then
      -- Typed text names something new; the provider is asked for next.
      name = choice.text:match("^%s*(.-)%s*$")
      if name == "" then
        return
      end
      local kinds = {}
      for index, provider in ipairs(ORDER) do
        kinds[index] = { id = provider, title = providers[provider].title .. " named " .. name }
      end
      key = rex.ui.pick({ title = "Create " .. name .. " as", items = kinds })
      if not key then
        return
      end
    else
      key, name = choice:match("^(.-)%z(.*)$")
    end
    if key == "rex" and name == "" then
      rex.client.queue("session.new")
      return
    end
    rex.client.queue("session.select", providers[key].open(name))
  end,
})
