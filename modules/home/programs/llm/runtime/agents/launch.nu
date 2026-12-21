use catalog.nu agent-catalog
use inspect.nu [inspect-harness inspect-sessions]
use info-view.nu show-info
use native-index.nu
use rex.nu [open-pane resume-command show status-report]

const usage = 'Usage: agents [HARNESS [ARGS...]]
       agents status [--host HOST] [--repo PATH] [--saved] [--json]
       agents attach SESSION
       agents new HARNESS [--host HOST] [--repo PATH] [--session NAME] [--detach]
       agents resume SESSION [--session NAME] [--detach]
       agents list [--all] [--details]
       agents info [HARNESS] [--json]
       agents board [--context CTX] [--project PROJECT] [--repo REPO] [--all] [--json] [TERMS...]
       agents threads [ARGS...]
       agents review SESSION [--json]
       agents handoff SESSION --to HOST --harness HARNESS [--preview | --apply] [--json]
       agents handoffs [--json]
       agents cloud HARNESS [--session ID | --environment ID] [--prompt TEXT] [--preview]
       agents control HARNESS ACTION [--preview] [--allow-host-control]
       agents devbox [ARGS...]

Run without arguments to see the agents running in Rex. Rex owns sessions,
panes, and agent status; status reads them from this machine and its hosts.
Harness arguments pass through unchanged. Use --json for scripts.'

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

# Show installed harnesses and recent sessions.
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

    let history = if $name != null { inspect-sessions $harnesses.0 }
    let info = {
        schema: 'sysinit.agents-info/v1'
        cwd: $env.PWD
        harnesses: $harnesses
        history: $history
    }
    if $json {
        $info | to json --raw
    } else {
        show-info $info ($name != null)
    }
}

def --wrapped "main threads" [...args: string] {
    exec agents-threads ...$args
}

# Open the Taskwarrior board or emit the same projection as JSON.
def "main board" [
    --all                # Include tasks outside the current repository.
    --context: string    # Select a Taskwarrior context for this invocation.
    --project: string    # Filter by Taskwarrior project.
    --repo: string       # Filter by repository.
    --json               # Print the board as JSON.
    ...terms: string     # Additional Taskwarrior filters.
] {
    let flags = [
        ...(if $all { [--all] } else { [] })
        ...(option '--context' $context)
        ...(option '--project' $project)
        ...(option '--repo' $repo)
        ...(if $json { [--json] } else { [] })
    ]
    exec task-board ...$flags -- ...$terms
}

def option [flag: string, value?: string] {
    if $value == null { [] } else { [$flag $value] }
}

def print-status [
    host
    repo
    saved: bool
    json: bool
] {
    let report = status-report $host --saved=$saved | update sessions {|all|
        if $repo == null { return $all.sessions }
        let root = $repo | path expand
        $all.sessions | where {|row| $row.repo? != null and ($row.repo == $root or ($row.repo | str starts-with $'($root)/')) }
    }
    if $json {
        print ($report | to json --raw)
    } else {
        for diagnostic in $report.diagnostics { print --stderr $diagnostic }
        if ($report.sessions | is-empty) {
            print 'No agents are running in Rex.'
        } else {
            print (
                $report.sessions
                | each {|row| {Host: $row.host, Harness: $row.harness, Status: $row.status, Title: $row.title, Session: $row.rex_label?, Reference: $row.ref} }
                | table --theme light --index false
            )
        }
    }
    # An unreachable host is an error only when it was the one asked for.
    if $host != null and ($report.diagnostics | is-not-empty) { exit 1 }
}

# Show the agents running in Rex on this machine and its hosts.
def "main status" [
    --host: string    # Read one host: local, or a label from rex hosts.
    --repo: string    # Keep the agents working in this directory.
    --saved           # Include conversations captured on this machine.
    --json            # Print the report as JSON.
] {
    print-status $host $repo $saved $json
}

# The earlier name of status, which always listed saved conversations.
def "main sessions" [--host: string, --repo: string, --json] {
    print-status $host $repo true $json
}

def find-session [ref: string, --saved] {
    let host = $ref | split row '/' | get 1? | default '' | url decode
    let row = (status-report $host --saved=$saved).sessions | where ref == $ref | get 0?
    if $row == null { error make {msg: $'No session ($ref). Copy a reference from agents status.'} }
    $row
}

# Read conversation evidence and checkout state on the owning host.
def "main review" [session: string, --json] {
    let output = if $json { [--json] } else { [] }
    exec task-board session review ...$output -- $session
}

# Go to a running agent: focus its pane and show its session in the Rex app.
def "main attach" [ref: string] {
    let row = find-session $ref
    if not $row.actions.attach { error make {msg: 'This conversation is not running. Use agents resume.'} }
    show $row.host $row
}

# Reopen a saved conversation with its harness in a new Rex tab or session.
def "main resume" [
    ref: string
    --session: string    # Open a new Rex session with this name instead of a tab.
    --detach             # Leave the app on the session it shows.
] {
    let row = find-session $ref --saved
    if not $row.actions.resume { error make {msg: 'This conversation is running or its harness cannot resume it. Use agents attach.'} }
    print (
        open-pane $row.host $row.harness (resume-command $row) $row.repo $session $detach
        | to json --raw
    )
}

# Preview a transfer. Use --apply to create it and --expect to bind it to a preview.
def "main handoff" [
    session: string
    --to: string
    --harness: string
    --preview
    --apply
    --expect: string
    --json
] {
    let flags = [
        ...(option '--to' $to)
        ...(option '--harness' $harness)
        ...(option '--expect' $expect)
        ...(if $preview { [--preview] } else { [] })
        ...(if $apply { [--apply] } else { [] })
        ...(if $json { [--json] } else { [] })
    ]
    exec task-board session handoff ...$flags -- $session
}

# List completed handoffs and destination references.
def "main handoffs" [--json] {
    let output = if $json { [--json] } else { [] }
    exec task-board session handoffs ...$output
}

# Start a harness in a new Rex tab or session, on this machine or a host.
def "main new" [
    harness: string
    --host: string       # A label from rex hosts. The harness starts there.
    --repo: string       # Working directory. Defaults to this one on this machine.
    --session: string    # Open a new Rex session with this name instead of a tab.
    --detach             # Leave the app on the session it shows.
] {
    let agent = select-harness (launch-choices --all) $harness
    let cwd = $repo | default (if $host == null { $env.PWD })
    let argv = [
        $agent.command
        ...($agent.launch.startArgs? | default [])
    ]
    print (open-pane ($host | default local) $agent.name $argv $cwd $session $detach | to json --raw)
}

def runtime-command [
    agent: record
    args: list<string>
    preview: bool
    check_repo: bool
    --record-environment: string
] {
    if $preview {
        {command: $agent.command, args: $args, cwd: $env.PWD} | to json --raw
    } else {
        if not $agent.available { error make {msg: $"($agent.command) is unavailable on PATH."} }
        if $record_environment != null { exec task-board session cloud-receipt submit $agent.name $record_environment ...$args }
        if $check_repo {
            let check = ^task-board session check-transfer | complete
            if $check.exit_code != 0 {
                error make {
                    msg: ($check.stderr | str trim)
                }
            }
        }
        exec $agent.command ...$args
    }
}

# Open the hosted picker, continue a known hosted ID, or submit a new prompt.
def "main cloud" [
    harness: string
    --session: string
    --prompt: string
    --environment: string
    --preview
] {
    let agent = select-harness (launch-choices --all) $harness
    let cloud = $agent.launch.cloud?
    if $cloud == null { error make {msg: $"($agent.label) has no registered cloud runtime."} }
    if $session != null and $environment != null {
        error make {msg: 'An existing hosted session already has an environment.'}
    }
    if $prompt != null and (($prompt | str trim | is-empty) or ($prompt | str starts-with '-')) {
        error make {msg: 'Enter a nonempty cloud prompt that starts with text.'}
    }
    let args = if $session != null {
        if $session !~ $cloud.sessionPattern { error make {msg: $"Invalid hosted ($agent.label) session ID."} }
        if $prompt == null {
            $cloud.resume | append $session
        } else {
            $cloud.followup | each {|arg|
                match $arg {
                    '{session}' => $session
                    '{prompt}' => $prompt
                    _ => $arg
                }
            }
        }
    } else if $prompt != null {
        let description = $prompt | str trim
        if $cloud.attachURLPattern? != null and ($description =~ $cloud.sessionPattern or $description =~ $cloud.attachURLPattern) {
            error make {
                msg: 'The provider treats this description as an existing session. Use --session ID or describe the new task.'
            }
        }
        if $environment == null or $environment !~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$' { error make {msg: 'Choose a hosted environment with --environment ID.'} }
        $cloud.submit | each {|arg|
            match $arg {
                '{environment}' => $environment
                '{prompt}' => $prompt
                _ => $arg
            }
        }
    } else {
        if $cloud.browse? == null { error make {msg: 'Choose --session ID or --prompt TEXT --environment ID.'} }
        if $environment != null and $environment !~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$' { error make {msg: 'Invalid cloud environment ID.'} }
        $cloud.browse | append (option $cloud.environment $environment)
    }
    if $session == null and $prompt != null {
        runtime-command $agent $args $preview true --record-environment $environment
    } else {
        runtime-command $agent $args $preview ($prompt != null)
    }
}

# Run one native remote-control operation. Codex stop affects its host daemon.
def "main control" [
    harness: string
    action: string
    --preview
    --allow-host-control
] {
    let catalog = agent-catalog
    let agent = select-harness $catalog.agents $harness
    let actions = $agent.launch.remoteControl? | default {}
    let args = $actions | get --optional $action
    if $args == null {
        error make {
            msg: $"Unsupported remote-control action for ($agent.label). Available: ($actions | columns | str join ', ')."
        }
    }
    let scope = $agent.launch.remoteControlScope
    let protected = $catalog.localOnlyRepositories? | default [] | is-not-empty
    let host_control = $scope == 'host' and $action != 'stop' and $protected
    if $preview {
        return ({
            command: $agent.command
            args: $args
            cwd: $env.PWD
            scope: $scope
            requires_allow_host_control: $host_control
        } | to json --raw)
    }
    if $host_control and not $allow_host_control {
        error make {
            msg: 'This action controls the host daemon. To enable it on this machine with local-only repositories, use --allow-host-control from a permitted personal checkout.'
        }
    }
    (runtime-command
        $agent
        $args
        false
        ($action != 'stop' and ($scope == 'session' or $protected))
    )
}

def --wrapped "main devbox" [...args: string] {
    if ($args | is-empty) { exec ere devbox attach }
    exec ere devbox ...$args
}

# Read native session metadata on this machine for the session index.
def "main native-index" [--harness: string, --id: string] {
    native-index --harness $harness --id $id | to json --raw
}

def --wrapped main [name?: string, ...args: string] {
    if $name in [help -h --help] {
        print $usage

        return
    }

    if $name == null {
        print-status null null false false
        return
    }
    let selected = select-harness (launch-choices --all) $name
    if not $selected.available { error make {msg: $"Agent command ($selected.command) is unavailable on PATH."} }
    exec $selected.command ...$args
}
