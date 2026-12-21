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

-- Rex runs an action on this machine, whichever server holds the focused
-- session, and names that server in ctx.server. The app looks a queued
-- session up on this machine only, so for a session of another server that
-- server asks the app, as one of its own clients.
local function show(ctx, api, session_id, window_id)
  local args = { session_id = session_id, window_id = window_id }
  if not ctx.server then
    rex.client.queue("session.select", args)
    return
  end
  for _, client in ipairs(assert(api.call("client.list")).clients or {}) do
    local shows = false
    for _, shown in ipairs(client.session_ids or {}) do
      shows = shows or shown == ctx.session_id
    end
    if shows and client.info and client.info.kind == "app" then
      assert(api.call("client.perform", {
        client_id = client.client_id,
        action = "session.select",
        args = args,
      }))
      return
    end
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
      show(ctx, api, ctx.session_id, tab.window_id)
    end
  end,
})

-- Sessions of the focused session's host, in the order the sidebar lists them.
rex.action({
  name = "sysinit_session_goto",
  title = "Go to Session of This Host by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(ctx, a)
    local api = ctx.server and rex.server(ctx.server) or rex
    local session = (assert(api.call("session.list")).sessions or {})[a.index]
    if session then
      show(ctx, api, session.session_id)
    end
  end,
})

return M
