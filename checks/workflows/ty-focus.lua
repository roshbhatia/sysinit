local source, path, address = table.unpack(arg)
local contents = assert(io.open(path, "r"))
local expected = contents:read("*a")
contents:close()

local activated, selected, callback, attached
local function pane(domain)
  return {
    get_domain_name = function()
      return domain
    end,
    get_user_vars = function()
      return { SYSINIT_PANE_ADDRESS = selected and address or nil }
    end,
    activate = function()
      activated = domain
    end,
  }
end
local tab = {
  panes = function()
    return { pane("ssh:lv426"), pane("ssh:arrakis") }
  end,
}
local window = {
  tabs = function()
    return { tab }
  end,
  get_workspace = function()
    return "arrakis workspace"
  end,
}

package.loaded.wezterm = {
  on = function(event, fn)
    assert(event == "update-status")
    callback = fn
  end,
  json_parse = function(body)
    assert(body == expected and body:find(address, 1, true))
    local expires = assert(tonumber(body:match('"expires":(%d+)')))
    local workspace = assert(body:match('"workspace":"([^"]+)"'))
    return { host = "arrakis", address = address, expires = expires, workspace = workspace }
  end,
  mux = {
    get_domain = function(name)
      assert(name == "ssh:arrakis")
      return {
        state = function()
          return attached and "Attached" or "Detached"
        end,
        attach = function()
          attached = true
        end,
      }
    end,
    all_windows = function()
      return { window }
    end,
    set_active_workspace = function(name)
      selected = name
    end,
    get_active_workspace = function()
      return selected
    end,
  },
}

dofile(source)(path)
callback()
assert(attached and activated == nil)
callback()
assert(selected == "arrakis workspace" and activated == nil)
callback()
assert(selected == "arrakis workspace" and activated == "ssh:arrakis")
activated = nil
callback()
assert(activated == nil)
