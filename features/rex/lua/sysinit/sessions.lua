-- Sessions come from providers. A provider is a table:
--   name   the key it is registered and addressed by
--   title  what the picker calls the kind of session it makes
--   rows() the sessions it can open: { name, title?, icon?, detail? }
--   open(name) opens or creates one and returns what `session.select`
--              takes, or nil when it has already asked the app itself
-- Another source of sessions, such as a remote host, is one more file in
-- providers/ and one more line in init.lua.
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
  title = "New Session From",
  category = "Session",
  run = function()
    local items = {}
    for _, key in ipairs(M.order) do
      for _, row in ipairs(M.providers[key].rows()) do
        items[#items + 1] = {
          id = key .. "\0" .. row.name,
          title = row.title or row.name,
          icon = row.icon,
          detail = row.detail,
        }
      end
    end
    local choice = rex.ui.pick({
      title = "New session from",
      placeholder = "Pick one, or type a name for a new one",
      items = items,
      allow_other = true,
    })
    if not choice then
      return
    end
    if type(choice) ~= "table" then
      M.open(choice:match("^(.-)%z(.*)$"))
      return
    end
    -- Typed text names something new; the provider is asked for next.
    local name = choice.text:match("^%s*(.-)%s*$")
    if name == "" then
      return
    end
    local kinds = {}
    for index, key in ipairs(M.order) do
      kinds[index] = { id = key, title = M.providers[key].title .. " named " .. name }
    end
    local key = rex.ui.pick({ title = "Create " .. name .. " as", items = kinds })
    if key then
      M.open(key, name)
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
