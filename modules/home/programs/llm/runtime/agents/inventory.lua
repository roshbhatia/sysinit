-- What `agents status` reads from one session: every terminal with the
-- status, processes, resume command, and title its programs reported. A
-- script is attached to one session, so the caller runs it once per session
-- and names the session in `session`.
local TERMINAL = "com.superlogical.terminal"
local session = rex.args.session

local blocks = {}
for _, block in
  ipairs(assert(rex.call("session.list_blocks", { session_id = session })).blocks or {})
do
  if block.creator_name == TERMINAL then
    local function read(method)
      local ok, result = pcall(rex.call, "block.method", {
        session_id = session,
        block_id = block.block_id,
        method = method,
      })
      return ok and result or nil
    end
    blocks[#blocks + 1] = {
      block_id = block.block_id,
      window_id = block.window_id,
      status = read("program_status"),
      process = read("process"),
      resume = read("program_resume_records"),
      title = read("title"),
    }
  end
end
return { blocks = blocks }
