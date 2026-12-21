-- Sessions come from providers. A provider is a table:
--   name   the key it is registered and addressed by
--   title  what the picker calls the source, in the plural
--   icon   the picker's icon for it
--   rows() the sessions it can open: { name, title?, icon?, detail? }.
--          A provider without rows opens its own picker.
--   open(name) opens or creates one and returns what `session.select`
--              takes, or nil when it has already asked the app itself
-- Another source of sessions is one more file in providers/ and one more
-- line in init.lua; the picker lists them in that order.
local M = { providers = {}, order = {} }

local SHELL = "com.superlogical.terminal.shell"

-- One tab of a new session: a shell in `cwd`.
function M.tab(label, cwd)
  return {
    window_label = label,
    layout = rex.layout.block({
      flavor = SHELL,
      options = { cwd = cwd, command = sysinit.shell, shell = "none" },
    }),
  }
end

function M.register(provider)
  M.providers[provider.name] = provider
  M.order[#M.order + 1] = provider.name
end

function M.open(name, session)
  local target = M.providers[name].open(session)
  if target then
    rex.client.queue("session.select", target)
  end
end

-- Only an action may ask a question in the palette or queue a client action,
-- so the keys are bound to these actions.
rex.action({
  name = "sysinit_new_session",
  title = "New Session From:",
  category = "Session",
  run = function()
    local sources = {}
    for index, key in ipairs(M.order) do
      local provider = M.providers[key]
      sources[index] = { id = key, title = provider.title, icon = provider.icon }
    end
    local key = rex.ui.pick({ title = "New session from:", items = sources })
    if not key then
      return
    end
    local provider = M.providers[key]
    if not provider.rows then
      M.open(key)
      return
    end
    local items = {}
    for index, row in ipairs(provider.rows()) do
      items[index] = {
        id = row.name,
        title = row.title or row.name,
        icon = row.icon,
        detail = row.detail,
      }
    end
    local choice = rex.ui.pick({
      title = provider.title .. ":",
      placeholder = "Pick one, or type a name for a new one",
      items = items,
      allow_other = true,
    })
    -- Typed text names something new.
    if type(choice) == "table" then
      choice = choice.text:match("^%s*(.-)%s*$")
    end
    if choice and choice ~= "" then
      M.open(key, choice)
    end
  end,
})

-- A new window alone mirrors the focused session; a new session gives it
-- its own tabs, a fresh shell, and a sidebar entry.
rex.action({
  name = "sysinit_new_window",
  title = "New Window With Its Own Session",
  category = "Session",
  run = function()
    rex.client.queue("client.window.new")
    rex.client.queue("session.new")
  end,
})

-- An action runs on this machine. While the focused session is on another
-- server, ctx.server names it and a plain rex.call goes there. The app looks
-- a queued session up on this machine only, so a session of another server
-- is shown by that server, which asks the app as one of its own clients.
-- `server` is nil for this machine.
local function show(ctx, server, session_id, window_id)
  local args = { session_id = session_id, window_id = window_id }
  if not server then
    rex.client.queue("session.select", args)
    return
  end
  local api = rex.server(server)
  local app
  for _, client in ipairs(assert(api.call("client.list")).clients or {}) do
    if client.info and client.info.kind == "app" then
      -- With two app windows, the one that shows the focused session.
      for _, shown in ipairs(client.session_ids or {}) do
        if shown == ctx.session_id then
          app = client.client_id
        end
      end
      app = app or client.client_id
    end
  end
  if app then
    assert(api.call("client.perform", { client_id = app, action = "session.select", args = args }))
  end
end

-- Rex's own "Go to Tab" counts the tabs of every session in the sidebar.
-- This counts only the tabs of the focused session, on whichever host.
rex.action({
  name = "sysinit_tab_goto",
  title = "Go to Tab of This Session by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(ctx, a)
    local api = ctx.server and rex.server(ctx.server) or rex
    local view = assert(api.call("session.view", { session_id = ctx.session_id }))
    local tab = (view.windows or {})[a.index]
    if tab then
      show(ctx, ctx.server, ctx.session_id, tab.window_id)
    end
  end,
})

-- Sessions of this machine and then of each connected host, by host name.
local function every_session(ctx)
  local found = {}
  local function add(server, sessions)
    for _, session in ipairs(sessions or {}) do
      found[#found + 1] = { server = server, session_id = session.session_id }
    end
  end
  if ctx.server then
    -- Only the command line still reaches this machine's server.
    local listed = rex.exec({ sysinit.rex, "session", "list", "--json" })
    add(nil, listed and listed.ok and rex.json.decode(listed.stdout).sessions)
  else
    add(nil, assert(rex.call("session.list")).sessions)
  end
  for _, name in ipairs(rex.servers()) do
    -- A host that does not answer has no sessions to go to.
    local ok, listed = pcall(rex.server(name).call, "session.list")
    add(name, ok and listed and listed.sessions)
  end
  return found
end

rex.action({
  name = "sysinit_session_goto",
  title = "Go to Session by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(ctx, a)
    local target = every_session(ctx)[a.index]
    if target then
      show(ctx, target.server, target.session_id)
    end
  end,
})

-- The session after or before the focused one in the same order, around the
-- ends.
rex.action({
  name = "sysinit_session_step",
  title = "Go to the Next or Previous Session",
  category = "Session",
  args = { by = "integer" },
  run = function(ctx, a)
    local found = every_session(ctx)
    for index, session in ipairs(found) do
      if session.session_id == ctx.session_id and session.server == ctx.server then
        local target = found[(index - 1 + a.by) % #found + 1]
        show(ctx, target.server, target.session_id)
        return
      end
    end
  end,
})

return M
