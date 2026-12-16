def remote-mux [host: string, command: string] {
    # SSH may start Nushell on the host. Expand HOME inside POSIX sh.
    ^timeout 8s ssh -o BatchMode=yes -o ConnectTimeout=3 -- $host $"sh -c '($command)'" | complete
}

# Headless callers have no pane socket. Use the same managed mux for
# discovery, address generation and any subsequent pane operation.
def --env select-local-mux [] {
    let socket = $env.HOME | path join .local state wezterm mux.sock
    if ($env.WEZTERM_UNIX_SOCKET? | is-empty) and ($socket | path type) == socket {
        $env.WEZTERM_UNIX_SOCKET = $socket
    }
}

def snapshot [host: string] {
    let outputs = if $host == local {
        let report = try { (^agent-sessions | complete).stdout } catch { '' }
        let panes = try { (^ty panes --addresses | complete).stdout } catch { '' }
        [$report $panes]
    } else {
        let result = remote-mux $host 'agent-sessions --mux | jq -c .; WEZTERM_UNIX_SOCKET="$HOME/.local/state/wezterm/mux.sock" ty panes --addresses'
        if $result.exit_code == 0 {
            $result.stdout | lines
        } else {
            []
        }
    }

    let catalog = try {
        $outputs.0 | from json --strict
    } catch {
        {}
    }
    let panes = try {
        $outputs.1 | from json --strict | get panes
    } catch {
        []
    }

    if $catalog.discovery_state? != fresh or $catalog.agents? == null {
        return {
            host: $host
            state: unavailable
            agents: []
        }
    }

    let agents = $catalog.agents | each {|agent|
        let pane = $panes | where {|row| $row.pane_id == $agent.pane_id and $row.tty_name? == $agent.tty? } | get 0?
        $agent | merge {address: $pane.address?, pane_workspace: $pane.workspace?, pane_title: $pane.title?}
    }
    {host: $host, state: fresh, agents: $agents}
}

def agent-checkout [row: record] {
    let dir = [$row.worktree? $row.repo?] | compact | where {|value| $value != '' } | get 0?
    if $dir != null and ($dir | str starts-with '/') {
        $dir | path expand --no-symlink
    }
}

def current-pane [selected: record, checkout?: string] {
    let live = snapshot $selected.host
    let matches = $live.agents | where {|row|
        $row.address == $selected.address and $row.tty? == $selected.tty? and $row.agent == $selected.agent and $row.session_id? == $selected.session_id? and ($checkout == null or (agent-checkout $row) == $checkout)
    }
    if ($matches | length) != 1 { error make {msg: 'That agent pane is no longer available.'} }
    $matches.0
}

def use-pane [selected: record, checkout?: string, --read] {
    select-local-mux
    let address = $selected.address?
    if $address == null or $address !~ '^pane:[0-9a-f]{64}:\d+$' {
        error make {msg: 'That agent pane has no live mux address.'}
    }

    if $read {
        let result = if $selected.host == local {
            ^ty pane read $address | complete
        } else {
            remote-mux $selected.host $'export WEZTERM_UNIX_SOCKET="$HOME/.local/state/wezterm/mux.sock"; ty pane read ($address)'
        }
        if $result.exit_code != 0 {
            error make {
                msg: ($result.stderr | str trim)
            }
        }
        # Discard the captured bytes if another process took over during the read.
        current-pane $selected $checkout | ignore
        return $result.stdout
    }

    let pane = current-pane $selected $checkout
    if $selected.host == local {
        ^ty pane focus $address | ignore
    } else {
        let command = $'export WEZTERM_UNIX_SOCKET="$HOME/.local/state/wezterm/mux.sock"; ty pane publish --tty ($address) && ty pane focus ($address)'
        let focused = remote-mux $selected.host $command
        if $focused.exit_code != 0 {
            error make {
                msg: ($focused.stderr | str trim)
            }
        }
        ^ty pane present $selected.host $address $pane.pane_workspace | ignore
    }
}

export def report [...hosts: string] {
    select-local-mux
    let snapshots = [local] ++ $hosts | uniq | par-each {|host| snapshot $host }

    let agents = $snapshots | each {|snapshot|
        $snapshot.agents | each {|agent|
            let rank = match $agent.status {
                waiting => 0
                done => 1
                _ => 2
            }

            $agent | merge {host: $snapshot.host, rank: $rank}
        }
    } | flatten | sort-by rank host workspace pane_id | reject rank

    {
        hosts: ($snapshots | select host state)
        agents: $agents
    }
}

export def main [
    --json
    --focus: string
    --read: string
    --checkout: string
    --harness: string
    --session-id: string
    ...hosts: string
] {
    let address = $focus | default $read
    if $address == null and ($harness != null or $session_id != null or $checkout != null) { error make {msg: 'Choose a pane with --focus or --read.'} }
    if $focus != null and $read != null { error make {msg: 'Choose --focus or --read.'} }
    let report = report ...$hosts
    let agents = $report.agents

    if $address != null {
        if $json { error make {msg: 'Use --json to list agents, or select a pane action.'} }
        let owners = if ($hosts | is-empty) { [local] } else { $hosts }
        let matching = $agents | where {|row| $row.address == $address and $row.host in $owners }
        if ($matching | length) != 1 { error make {msg: 'Expected one live agent at that mux address.'} }
        if ($harness != null and $matching.0.agent != $harness) or ($session_id != null and ($matching.0.session_id? | default '') != $session_id) or ($checkout != null and (agent-checkout $matching.0) != $checkout) {
            error make {msg: 'The pane now belongs to another conversation. Refresh the session list.'}
        }
        return (use-pane $matching.0 $checkout --read=($read != null))
    }

    if $json {
        return ($report | to json --raw)
    }

    let unavailable = $report.hosts | where state == unavailable | get host | str join ', '

    if ($unavailable | is-not-empty) {
        print --stderr $"Agent status unavailable on ($unavailable)."
    }

    if ($agents | is-empty) {
        print 'No active agent reports.'

        return
    }

    let selected = $agents
    | insert label {|row| $"($row.status)  ($row.host) / ($row.workspace)  ($row.agent)  ($row.reason | default '')" }
    | input list --fuzzy --display label 'Agent activity'

    if $selected == null { return }

    use-pane $selected (agent-checkout $selected)
}
