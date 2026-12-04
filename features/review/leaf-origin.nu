export def origin-agent [pane: record] {
    let tty = $pane.tty_name | str replace --regex '^/dev/' ''
    let processes = ^ps -t $tty -o 'pid=,pgid=,tpgid=,comm=' | complete
    if $processes.exit_code != 0 { return null }
    let foreground = $processes.stdout
    | lines
    | parse --regex '^\s*(?<pid>\d+)\s+(?<group>\d+)\s+(?<foreground>\d+)\s+(?<command>.+)$'
    | where {|process| $process.group == $process.foreground }
    | update command {|process| $process.command | path basename }

    let opencode = $foreground | where command in [opencode opencode2]
    if ($opencode | length) == 1 {
        let state = $env.XDG_STATE_HOME? | default ($nu.home-dir | path join .local state)
        let session = try {
            open --raw ($state | path join opencode foreground $opencode.0.pid) | str trim
        }
        if ($session | is-empty) { return null }
        return {
            agent: opencode
            session: $session
            pid: $opencode.0.pid
            tty: $tty
        }
    }

    # A hook record can outlive its agent after the shell regains the terminal.
    let snapshot = ^agent-sessions | from json --strict
    if $snapshot.discovery_state != fresh { return null }
    let agents = $snapshot.agents | where {|agent|
        $agent.pane_id == $pane.pane_id and $agent.tty == $pane.tty_name and ($agent.session_id | is-not-empty)
    }
    if ($agents | length) != 1 { return null }
    let agent = $agents.0
    let matching = $foreground | where command == $agent.agent
    if ($matching | length) != 1 { return null }
    {
        agent: $agent.agent
        session: $agent.session_id
        pid: $matching.0.pid
        tty: $tty
    }
}
