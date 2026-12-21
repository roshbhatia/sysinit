# Rex owns live state: the sessions on this machine and its hosts, the
# programs in their panes, and the status those programs report. These
# commands read that state and act on it through the rex CLI.
use catalog.nu agent-catalog
use native-index.nu

const inventory = path self inventory.lua

# Atuin and Rex both report Claude Code as claude-code; the registry names it claude.
def harness-name []: string -> string {
    if $in == 'claude-code' { 'claude' } else { $in }
}

# Lua encodes an empty list as an empty object, and a missing one as nothing.
def as-list []: any -> list<any> {
    if ($in | describe) =~ '^(record|nothing)' { [] } else { $in }
}

# A queue job, a hook, or a shell outside Rex must not start a server.
def --wrapped rex-json [host: string, ...args: string] {
    let server = if $host == local { [] } else { [-S $host] }
    let result = ^rex --autostart=false --timeout 5s ...$server ...$args | complete
    if $result.exit_code != 0 {
        error make {
            msg: (
                $result.stderr
                | str trim
                | lines
                | get 0?
                | default 'rex failed'
                | str replace --regex '^Error: ' ''
            )
        }
    }
    $result.stdout | from json
}

# This machine and the hosts its Rex server knows, by label.
def rex-hosts [] {
    [
        local
        ...((rex-json local hosts list --json).hosts | get host.label)
    ]
}

# A reference escapes each part as one URL path segment, as task-board reads it.
def session-ref [parts: list<string>]: nothing -> string {
    $parts | each {|part|
        $part | split chars | each {|c| if $c =~ '^[A-Za-z0-9._~$&+:=@-]$' { $c } else { $c | url encode --all } } | str join
    } | str join '/'
}

def conversation-ref [
    host: string
    agent
    harness: string
    id: string
    cwd
] {
    let scope = if $agent.sessionScope? == checkout and $cwd != null { [$cwd] } else { [] }
    session-ref [session $host $harness $id ...$scope]
}

# One row for a terminal that runs a registered harness or reported a status.
def block-row [
    host: string
    session: record
    block: record
    agents: list<any>
] {
    let records = $block.status?.records? | as-list
    let foreground = $block.process?.foreground?.argv0? | default '' | path basename
    let resume = $block.resume?.records? | as-list | where {|r| $r.chosen? == true } | get 0?
    let agent = $agents | where {|a| $a.command in [$foreground $resume.program?] } | get 0?
    if ($records | is-empty) and $agent == null { return null }

    let main = $records | where {|r| $r.id? == null } | get 0? | default ($records | get 0?)
    let harness = $agent.name? | default (
        $main.effective_app?
        | default $main.app?
        | default unknown
        | harness-name
    )
    let cwd = $block.process?.foreground?.cwd? | default $resume.cwd?
    # A harness reports the command that resumes it; its last word is the conversation.
    let id = if $agent != null and $resume != null and ($resume.command | drop 1) == [
        $agent.command
        ...($agent.launch?.resumeArgs? | default [])
    ] {
        $resume.command | last
    }
    {
        ref: (
            if $id == null { session-ref [rex $host $block.block_id] } else { conversation-ref $host $agent $harness $id $cwd }
        )
        host: $host
        harness: $harness
        session_id: $id
        title: ($block.title?.title? | default $main.title? | default $session.label?)
        status: ($main.state? | default unknown)
        reason: $main.msg?
        repo: $cwd
        updated_at: $main.updated_at?
        subagents: ($records | where {|r| $r.id? != null and $r.state? != done } | length)
        rex_session: $session.session_id
        rex_label: $session.label?
        window_id: $block.window_id
        block_id: $block.block_id
        actions: {
            review: ($id != null)
            attach: true
            resume: false
        }
    }
}

def host-rows [host: string, agents: list<any>] {
    (rex-json $host ls --json).sessions | par-each --keep-order {|session|
        let read = rex-json $host -s $session.session_id do $inventory $'session=($session.session_id)' --json
        $read.blocks | as-list | each {|block| block-row $host $session $block $agents }
    } | flatten
}

# Conversations Atuin captured on this machine. Another host's are in its own store.
def saved-rows [agents: list<any>] {
    let listed = ^atuin threads list --this-host --exclude-subagents --style json | complete
    if $listed.exit_code != 0 {
        error make {
            msg: ($listed.stderr | str trim)
        }
    }
    $listed.stdout | from json | where {|t| ($t.session_id? | default '') != '' } | each {|thread|
        let harness = $thread.harness | harness-name
        let agent = $agents | where name == $harness | get 0?
        {
            ref: (conversation-ref local $agent $harness $thread.session_id $thread.cwd?)
            host: local
            harness: $harness
            session_id: $thread.session_id
            title: ($thread.title? | default ($thread.preview? | default '' | lines | get 0?) | default ($thread.cwd? | default '' | path basename) | str substring 0..79)
            status: saved
            repo: $thread.cwd?
            branch: $thread.git_branch?
            updated_at: $thread.updated_at?
            capture_id: $thread.atuin_id
            actions: {review: true, attach: false, resume: ($agent.launch?.resumeArgs? | is-not-empty)}
        }
    } | uniq-by ref
}

const ranks = [
    blocked
    error
    done
    working
    idle
    unknown
    saved
]

# Live agents from Rex, and with `saved` the conversations to resume.
export def status-report [host?: string, --saved] {
    let agents = (agent-catalog).agents
    let known = try {
        {
            hosts: (rex-hosts)
            diagnostics: []
        }
    } catch {|failure|
        {
            hosts: []
            diagnostics: [$'Rex: ($failure.msg)']
        }
    }
    if $host != null and ($known.diagnostics | is-empty) and $host not-in $known.hosts {
        error make {msg: $'Unknown Rex host ($host). Known: ($known.hosts | str join ", ").'}
    }
    let live = $known.hosts | where {|h| $host == null or $h == $host } | par-each --keep-order {|h|
        try { {rows: (host-rows $h $agents), diagnostics: []} } catch {|failure| {rows: [], diagnostics: [$'($h): ($failure.msg)']} }
    }
    let rows = $live | get rows | flatten
    let stored = if $saved and $host in [null local] {
        try {
            {
                rows: (saved-rows $agents)
                diagnostics: []
            }
        } catch {|failure|
            {
                rows: []
                diagnostics: [$'Captured conversations: ($failure.msg)']
            }
        }
    } else {
        {
            rows: []
            diagnostics: []
        }
    }
    let running = $rows | get ref
    {
        schema: 'sysinit.agent-sessions/v1'
        sessions: (
            $rows
            | append ($stored.rows | where ref not-in $running)
            | each {|row| $row | insert rank ($ranks | enumerate | where item == $row.status | get 0?.index | default 5) }
            | sort-by rank
            | reject rank
        )
        diagnostics: [
            ...$known.diagnostics
            ...($live | get diagnostics | flatten)
            ...$stored.diagnostics
        ]
    }
}

# The Rex app on this machine as a client of `host`. An app connects to each
# server it shows under one label, and only the local one over a unix socket.
def app-client [host: string] {
    let connected = {|c| $c.info?.kind? == app and $c.connection_state? == connected }
    let here = (rex-json local client ls --json).clients | where $connected | where {|c| $c.principal?.transport? == unix } | get 0?
    if $here == null { error make {msg: 'The Rex app on this machine is not connected to its server.'} }
    if $host == local { return $here.client_id }
    let there = (rex-json $host client ls --json).clients | where $connected | where {|c| $c.info.label? == $here.info.label? } | get 0?
    if $there == null { error make {msg: $'The Rex app on this machine is not connected to ($host).'} }
    $there.client_id
}

# Focus a pane and show its session and tab in the app.
export def show [host: string, pane: record] {
    rex-json $host focus -s $pane.rex_session $pane.block_id | ignore
    (rex-json
        $host
        -C
        (app-client $host)
        do
        session.select
        $'session_id=($pane.rex_session)'
        $'window_id=($pane.window_id)'
    ) | ignore
}

# Start `argv` in a new tab of the caller's session. A new session holds it
# instead when `session` names one or the caller has no pane on that server.
export def open-pane [
    host: string
    label: string
    argv: list<string>
    cwd
    session
    detach: bool
] {
    let directory = if $cwd == null { [] } else { [--cwd $cwd] }
    let pane = if $session == null and $host == local and ($env.REX_BLOCK? | is-not-empty) {
        let made = (rex-json
            $host
            run
            ...$directory
            --label
            $label
            $'--focus=(not $detach)'
            --json
            --
            ...$argv
        )
        {
            rex_session: (rex-json $host block inspect -s $made.block_ids.0 --json $made.block_ids.0).session_id
            window_id: $made.window_id
            block_id: $made.block_ids.0
        }
    } else {
        let made = (rex-json
            $host
            new
            ($session | default $label)
            ...$directory
            --window
            $label
            --json
            --
            ...$argv
        )
        {
            rex_session: $made.session_id
            window_id: $made.initial_windows.0.window_id
            block_id: $made.initial_windows.0.block_ids.0
        }
    }
    if not $detach { show $host $pane }
    $pane | insert host $host
}

# The command that reopens a saved conversation in its own harness.
export def resume-command [row: record] {
    let agent = (agent-catalog).agents | where name == $row.harness | get 0?
    let indexed = $agent.launch.indexedResumeArgs? | default []
    let args = if ($indexed | is-empty) {
        $agent.launch.resumeArgs? | default []
    } else {
        $indexed
    }
    if ($args | is-empty) { error make {msg: $'($row.harness) has no registered resume command.'} }
    # Pi reopens a conversation by its file, which only its own index knows.
    let target = if $agent.sessionProvider? == pi-jsonl {
        let found = (native-index --harness $row.harness --id $row.session_id).sessions | where cwd == $row.repo | get 0?.path
        if $found == null { error make {msg: $'No saved Pi session file for ($row.session_id).'} }
        $found
    } else {
        $row.session_id
    }
    [$agent.command ...$args $target]
}
