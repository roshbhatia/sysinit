use catalog.nu agent-catalog
use attention.nu
use inspect.nu [inspect-harness inspect-sessions]
use info-view.nu show-info

const usage = 'Usage: agents [HARNESS [ARGS...]]
       agents list [--all] [--details]
       agents info [HARNESS] [--json]
       agents attention [--json | --focus ADDRESS] [HOST...]
       agents center [--host HOST]
       agents launch
       agents providers
       agents devbox [ERE DEVBOX ARGS...]
       agents threads [ARGS...]

Run without arguments to review sessions. Use agents launch to choose a harness.
Harness arguments pass through unchanged. Use info --json for scripts.'

def launch-choices [--all] {
    let catalog = agent-catalog
    let favorites = $catalog.favorites? | default [] | enumerate

    $catalog.agents
    | where {|agent| $all or $agent.available }
    | each {|agent|
        let rank = $favorites | where item == $agent.name | get -o 0.index | default ($favorites | length)
        $agent | insert rank $rank
    }
    | sort-by rank label
    | reject rank
}

def "main list" [--all, --details] {
    let choices = launch-choices --all=$all

    if $details {
        $choices | to json --raw
    } else {
        $choices | select name label command available | to json --raw
    }
}

def select-harness [choices: list<any>, name: string] {
    let selected = $choices | where {|entry| $entry.name == $name or $entry.command == $name } | get 0?
    if $selected == null { error make {msg: $"Unknown agent ($name). Run agents list --all."} }
    $selected
}

# Show installed harnesses, live panes, and recent sessions.
def "main info" [name?: string, --json] {
    let choices = launch-choices --all
    let selected = if $name == null {
        $choices
    } else {
        [
            (select-harness $choices $name)
        ]
    }
    let harnesses = $selected | par-each --keep-order {|harness| inspect-harness $harness }

    let names = $harnesses | each {|harness| $harness.name }
    let live = attention report | update agents {|record|
        $record.agents | where {|agent| $agent.agent in $names }
    }
    let history = if $name != null { inspect-sessions $harnesses.0 }
    let info = {
        schema: 'sysinit.agents-info/v1'
        cwd: $env.PWD
        harnesses: $harnesses
        live: $live
        history: $history
    }
    if $json {
        $info | to json --raw
    } else {
        show-info $info ($name != null)
    }
}

def --wrapped "main threads" [...args: string] {
    exec threads ...$args
}

def "main attention" [--json, --focus: string, ...hosts: string] {
    attention --json=$json --focus=$focus ...$hosts
}

# Run the Agent Command Center in the current terminal.
def "main center" [--host: string] {
    let target = if $host == null { [] } else { [--host $host] }
    exec task-board --center ...$target
}

def --wrapped "main devbox" [...args: string] {
    if ($args | is-empty) { exec ere devbox attach }
    exec ere devbox ...$args
}

def "main providers" [] {
    exec task-board --list-providers
}

def "main launch" [] {
    let installed = launch-choices | select label command
    let entries = if (which threads | where type == external | is-not-empty) {
        $installed | append {label: 'Captured conversations', command: threads}
    } else {
        $installed
    }
    if ($entries | is-empty) { error make {msg: 'No registered agent commands or threads command are on PATH.'} }
    let agent = $entries | input list --fuzzy --display label 'Choose an agent or conversation:'
    if $agent != null { exec $agent.command }
}

def --wrapped main [name?: string, ...args: string] {
    if $name in [help -h --help] {
        print $usage

        return
    }

    if $name == null { exec task-board --center }
    let selected = select-harness (launch-choices --all) $name
    if not $selected.available { error make {msg: $"Agent command ($selected.command) is unavailable on PATH."} }
    exec $selected.command ...$args
}
