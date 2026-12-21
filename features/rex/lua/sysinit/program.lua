-- What runs in the focused pane. The keymap asks this before it decides
-- whether a ctrl chord belongs to Rex or to the program.
local M = {}

M.TERMINAL = "com.superlogical.terminal"
M.EDITORS = { "nvim", "vim", "hx" }

function M.join(...)
  local out = {}
  for _, list in ipairs({ ... }) do
    for _, name in ipairs(list) do
      out[#out + 1] = name
    end
  end
  return out
end

function M.foreground()
  local ok, result = pcall(rex.block.call, M.TERMINAL, "process", {})
  if not ok or type(result) ~= "table" then
    return nil
  end
  local process = result.foreground or result.child
  if not process then
    return nil
  end
  -- A Nix wrapper runs as ".claude-wrapped"; argv0 keeps the name it was
  -- started with.
  return (process.argv0 or process.name or ""):match("[^/]+$")
end

-- Neovim marks its title so Rex can tell it is running, and in which
-- directions it still has a window, even through ssh, where the foreground
-- process is only ssh. The marker is a run of zero-width characters after
-- the visible title: U+2063, then U+200B, U+200C, U+200D, U+2060 for h, j, k,
-- l. An older config writes "nvim[hl] file" instead. Returns the directions
-- as letters, or nil when the pane is not Neovim.
local MARK = "\226\129\163"
local EDGE = { h = "\226\128\139", j = "\226\128\140", k = "\226\128\141", l = "\226\129\160" }

function M.editor_edges()
  local ok, result = pcall(rex.block.call, M.TERMINAL, "title", {})
  local title = ok and type(result) == "table" and result.title or ""
  local visible = title:match("^nvim%[([hjkl]*)%]")
  if visible then
    return visible
  end
  local at = title:find(MARK, 1, true)
  if not at then
    return nil
  end
  local edges = ""
  for letter, bytes in pairs(EDGE) do
    if title:find(bytes, at, true) then
      edges = edges .. letter
    end
  end
  return edges
end

-- True when the foreground program is one of `names`.
function M.owns(names)
  local name = M.foreground()
  for _, candidate in ipairs(names) do
    if name == candidate then
      return true
    end
    -- A list that names Neovim also covers Neovim reached through ssh.
    if candidate == "nvim" and M.editor_edges() then
      return true
    end
  end
  return false
end

-- True when Neovim has a window in direction `letter`, false when it is at
-- that edge, nil when the pane is not Neovim.
function M.editor_takes(letter)
  local edges = M.editor_edges()
  if not edges then
    return nil
  end
  return edges:find(letter, 1, true) ~= nil
end

return M
