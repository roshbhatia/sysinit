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

-- Rex's own "Go to Tab" counts the tabs of every session in the sidebar.
-- This counts only the tabs of the focused session, on whichever host.
rex.action({
  name = "sysinit_tab_goto",
  title = "Go to Tab of This Session by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(ctx, a)
    local argv = { sysinit.rex, "window", "ls", "--json", "--session", ctx.session_id }
    if ctx.server then
      table.insert(argv, 2, "-S")
      table.insert(argv, 3, ctx.server)
    end
    local listed = assert(rex.exec(argv))
    local tab = (rex.json.decode(listed.stdout).windows or {})[a.index]
    if tab then
      -- The app shows its own choice of tab, so the app is asked, not the server.
      rex.client.queue("session.select", { session_id = ctx.session_id, window_id = tab.window_id })
    end
  end,
})

-- Sessions of this machine, in the order the sidebar lists them.
rex.action({
  name = "sysinit_session_goto",
  title = "Go to Session by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(_, a)
    local sessions = assert(rex.call("session.list")).sessions or {}
    local session = sessions[a.index]
    if session then
      rex.client.queue("session.select", { session_id = session.session_id })
    end
  end,
})

return M
