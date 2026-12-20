local commands = {}
local output = ""
local context = setmetatable({
  GetEntries = function()
    return {}
  end,
  Action = "",
  os = {
    getenv = function(key)
      if key == "SWAYSOCK" then
        return "/tmp/launcher-test.sock"
      end
      return os.getenv(key)
    end,
  },
  io = {
    popen = function(command)
      commands[#commands + 1] = command
      return {
        read = function()
          return output
        end,
        close = function()
          return true
        end,
      }
    end,
  },
}, { __index = _G })

local function loadMenu(path)
  assert(loadfile(path, "t", context))()
end

output = "Documentation\thttps://example.com\n"
loadMenu(arg[1])
local tabs = context.GetEntries()
assert(#tabs == 1 and tabs[1].Value == "https://example.com")

output = "42\tEditor\teditor\n"
loadMenu(arg[2])
local windows = context.GetEntries()
assert(#windows == 1 and windows[1].Value == "42")
