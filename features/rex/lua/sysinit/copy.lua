-- Copy mode with a leader. Entering copy mode also enters the `copy` key
-- mode, where space starts a sequence: o opens a link, c copies one, and y
-- puts a hint on every URL, path, and hash. Rex reports no cursor position
-- for copy mode, so a link is chosen from a list of the ones in the pane.
local program = require("sysinit.program")

local function links()
  local screen = rex.block.call(program.TERMINAL, "format", {})
  local seen, found = {}, {}
  for url in (screen.content or ""):gmatch("https?://[%w%-%._~:/%?#%[%]@!%$&'%*%+,;=%%]+") do
    url = url:gsub("[%.,;:!%?'%]]+$", "")
    if not seen[url] then
      seen[url] = true
      -- The newest link is the one most likely wanted.
      table.insert(found, 1, url)
    end
  end
  return found
end

local function leave()
  rex.client.queue("pane.copy_mode.exit")
  rex.client.queue("client.mode.exit_all")
end

-- Leaves copy mode, then asks which link `title` applies to.
local function choose(title)
  leave()
  local found = links()
  if #found == 0 then
    error("no links in this pane", 0)
  end
  local items = {}
  for index, url in ipairs(found) do
    items[index] = { id = url, icon = "link" }
  end
  return rex.ui.pick({ title = title, placeholder = "Filter links", items = items })
end

rex.action({
  name = "sysinit_copy_mode",
  title = "Enter Copy Mode With Leader Keys",
  category = "Pane",
  run = function()
    rex.client.queue("pane.copy_mode.enter")
    rex.client.queue("client.mode.enter", { name = "copy" })
  end,
})

rex.action({
  name = "sysinit_copy_mode_leave",
  title = "Leave Copy Mode",
  category = "Pane",
  args = { yank = "boolean?" },
  run = function(_, a)
    if a.yank then
      -- Yanking leaves copy mode by itself.
      rex.client.queue("pane.copy_mode.yank")
      rex.client.queue("client.mode.exit_all")
    else
      leave()
    end
  end,
})

rex.action({
  name = "sysinit_open_link",
  title = "Open a Link From the Pane",
  category = "Pane",
  run = function()
    local url = choose("Open link")
    if url then
      rex.client.queue("client.url.open", { url = url })
    end
  end,
})

rex.action({
  name = "sysinit_copy_link",
  title = "Copy a Link From the Pane",
  category = "Pane",
  run = function()
    local url = choose("Copy link")
    if url then
      local result = rex.exec(sysinit.copy, { stdin = url })
      if not (result and result.ok) then
        error("could not copy the link", 0)
      end
    end
  end,
})

rex.action({
  name = "sysinit_copy_hints",
  title = "Leave Copy Mode and Copy Text With Hints",
  category = "Pane",
  run = function()
    leave()
    rex.invoke("thumbs")
  end,
})

-- The keys that end copy mode also end the key mode.
rex.bind("copy/esc", "sysinit_copy_mode_leave")
rex.bind("copy/q", "sysinit_copy_mode_leave")
rex.bind("copy/y", "sysinit_copy_mode_leave", { yank = true })
rex.bind("copy/enter", "sysinit_copy_mode_leave", { yank = true })
rex.bind("copy/space>o", "sysinit_open_link")
rex.bind("copy/space>c", "sysinit_copy_link")
rex.bind("copy/space>y", "sysinit_copy_hints")
rex.bind("copy/f", "sysinit_copy_hints")
