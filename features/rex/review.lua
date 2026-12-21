-- The review link printed after an agent's turn is plain text, and Rex only
-- makes http and file links clickable. This action opens the same review for
-- the focused pane: the agent's last turn, or the uncommitted changes when no
-- turn is recorded for the directory.
local TERMINAL = "com.superlogical.terminal"

rex.action({
  name = "sysinit_review",
  title = "Review Agent Changes",
  category = "Pane",
  run = function(ctx)
    local processes = assert(rex.block.call(TERMINAL, "process", {}))
    local program = processes.foreground or processes.child or {}
    if not program.cwd then
      error("the focused pane reports no directory", 0)
    end
    local open = { sysinit.agentDiff, "--pane-id", ctx.block_id, "--cwd", program.cwd, "--review" }
    local turn =
      rex.exec({ open[1], open[2], open[3], open[4], open[5], "--last-turn", "--review" })
    if turn and turn.ok then
      return
    end
    -- Only a directory without a recorded turn falls back to the uncommitted
    -- changes; any other failure has already opened a pane.
    local reason = turn and turn.stderr or "agent-diff did not start"
    if not reason:find("No completed turn review", 1, true) then
      error(reason, 0)
    end
    local changes = rex.exec(open)
    if not (changes and changes.ok) then
      error(changes and changes.stderr or "agent-diff did not start", 0)
    end
  end,
})
