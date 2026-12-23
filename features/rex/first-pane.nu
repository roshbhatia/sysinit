# An interactive child Nu inherits the block ID from its parent shell.
if $nu.is-interactive and ($env.REX_BLOCK? | is-not-empty) and $env.SYSINIT_GREETING_BLOCK? != $env.REX_BLOCK {
    $env.SYSINIT_GREETING_BLOCK = $env.REX_BLOCK
    let first_pane = try {
        let sessions = (^@rex@ --autostart=false --timeout 1s session ls --json e> /dev/null | from json).sessions
        if ($sessions | length) == 1 {
            let panes = (
                ^@rex@ --autostart=false --timeout 1s block ls --session $sessions.0.session_id --json e> /dev/null
                | from json
            ).blocks
            ($panes | get block_id) == [$env.REX_BLOCK]
        } else {
            false
        }
    } catch {
        false
    }

    if $first_pane { ^@fastfetch@ }
}
