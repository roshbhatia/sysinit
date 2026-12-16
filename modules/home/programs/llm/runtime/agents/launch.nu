use catalog.nu agent-catalog
use attention.nu
use inspect.nu [inspect-harness inspect-sessions]
use info-view.nu show-info
use native-index.nu

const usage = 'Usage: agents [HARNESS [ARGS...]]
       agents list [--all] [--details]
       agents info [HARNESS] [--json]
       agents attention [--json | --focus ADDRESS] [HOST...]
       agents center [--host HOST]
       agents board [--context CTX] [--project PROJECT] [--repo REPO] [--all] [--workspaces] [--json] [TERMS...]
       agents sessions [--host HOST] [--repo REPO] [--json]
       agents review SESSION [--json]
       agents attach SESSION
       agents resume SESSION
       agents handoff SESSION --to HOST --harness HARNESS [--preview | --apply] [--json]
       agents handoffs [--json]
       agents new HARNESS [--host HOST] [--repo PATH]
       agents cloud HARNESS [--session ID | --environment ID] [--prompt TEXT] [--preview]
       agents control HARNESS ACTION [--preview] [--allow-host-control]
       agents launch
       agents providers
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
    exec agents-threads ...$args
}

def "main attention" [
    --json
    --focus: string
    --read: string
    --checkout: string
    --harness: string
    --session-id: string
    ...hosts: string
] {
    attention --json=$json --focus=$focus --read=$read --checkout=$checkout --harness=$harness --session-id=$session_id ...$hosts
}

# Open the Taskwarrior board or emit the same projection as JSON.
def "main board" [
    --all                # Include tasks outside the current repository.
    --context: string    # Select a Taskwarrior context for this invocation.
    --project: string    # Filter by Taskwarrior project.
    --repo: string       # Filter by repository.
    --workspaces         # Include linked agent workspaces.
    --json               # Print the board as JSON.
    ...terms: string     # Additional Taskwarrior filters.
] {
    let flags = [
        ...(if $all { [--all] } else { [] })
        ...(option '--context' $context)
        ...(option '--project' $project)
        ...(option '--repo' $repo)
        ...(if $workspaces { [--workspaces] } else { [] })
        ...(if $json { [--json] } else { [] })
    ]
    exec task-board ...$flags -- ...$terms
}

# Run the Agent Command Center in the current terminal.
def "main center" [
    --host: string
    --origin: string
    --title: string
    --fullscreen
] {
    let sizing = if $fullscreen { [--fullscreen] } else { [] }
    exec task-board --center ...(option '--host' $host) ...(option '--origin' $origin) ...(option '--title' $title) ...$sizing
}

def option [flag: string, value?: string] {
    if $value == null { [] } else { [$flag $value] }
}

# List sessions across hosts, or restrict discovery to one host.
def "main sessions" [--host: string, --repo: string, --json] {
    let output = if $json { [--json] } else { [] }
    exec task-board session sessions ...(option '--host' $host) ...(option '--repo' $repo) ...$output
}

# Read conversation evidence and checkout state on the owning host.
def "main review" [session: string, --json] {
    let output = if $json { [--json] } else { [] }
    exec task-board session review ...$output -- $session
}

# Open an existing terminal.
def "main attach" [session: string] {
    exec task-board session attach -- $session
}

# Start the selected saved conversation in its owning harness.
def "main resume" [session: string] {
    exec task-board session resume -- $session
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

# Start a new conversation with a registered harness.
def "main new" [harness: string, --host: string, --repo: string] {
    exec task-board session new ...(option '--host' $host) ...(option '--repo' $repo) -- $harness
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

def "main providers" [] {
    exec task-board --list-providers
}

# Read native session metadata on this machine for the session index.
def "main native-index" [--harness: string, --id: string] {
    native-index --harness $harness --id $id | to json --raw
}

def "main launch" [] {
    let installed = launch-choices | select label command
    let entries = $installed | append {label: 'Captured conversations', command: agents-threads}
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
