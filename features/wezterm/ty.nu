#!/usr/bin/env nu

# Structured control of seshy sessions and WezTerm panes for agents and launchers.

use ./mux.nu [wezterm-socket wezterm-mux-identity]

const version = "sysinit.ty/v1"

const usage = "ty: inspect and control seshy sessions in WezTerm

Usage:
  ty catalog
  ty sessions
  ty panes [--addresses]
  ty clients
  ty shortcuts
  ty shortcut <provider> <name> [args...]
  ty shortcut <provider> <name> --context <hex-json> [args...]
  ty pane center [pane-id-or-address]
  ty session open <session-id-or-name>
  ty session launch <session-id-or-name>
  ty session switch <session-id-or-name>
  ty pane address [pane-id]
  ty pane context [pane-id-or-address]
  ty pane publish [--tty] [pane-id-or-address]
  ty pane split <pane-id> --direction left|right|down|up|float [--cwd PATH] [--percent N]
  ty pane spawn <pane-id> --direction left|right|down|up|float [--cwd PATH] [--percent N] -- <command> [args...]
  ty pane run [pane-id] [--direction DIRECTION] [--cwd PATH] [--percent N] -- <command> [args...]
  ty pane read <pane-id>
  ty pane wait <pane-id> <text> [--timeout <duration>]
  ty pane send [--submit] <pane-id> [text...]
  ty pane focus <pane-id>
  ty pane present <host> <pane-address> <workspace>
  ty pane close <pane-id>

Catalog and action results use JSON. Pane read writes terminal text directly.
Pane actions also accept addresses for the selected local mux.
Pane send reads text from stdin when no text argument is supplied.
"

# Usage errors exit 2 and operational errors exit 1, as callers branch on the code.
def usage-error [message: string] {
    error make {msg: $message, help: "usage"}
}

def tool [name: string] {
    match $name {
        "sy" => ($env.SYSINIT_TY_SY? | default "sy")
        "wezterm" => ($env.SYSINIT_TY_WEZTERM? | default "wezterm")
        "env" => ($env.SYSINIT_TY_ENV? | default "env")
    }
}

def call [
    name: string
    args: list<string>
    input?: string
    --timeout: duration = 15sec
] {
    let binary = (tool $name)
    let seconds = ($timeout / 1sec) | into string

    let result = if $input == null {
        ^timeout $seconds $binary ...$args | complete
    } else {
        $input | ^timeout $seconds $binary ...$args | complete
    }

    if $result.exit_code != 0 {
        let detail = $result.stderr | str trim
        let base = $binary | path basename

        error make {
            msg: (
                if ($detail | is-empty) { $"($base): exit status ($result.exit_code)" } else { $"($base): exit status ($result.exit_code): ($detail)" }
            )
        }
    }

    $result.stdout
}

def emit [value: record] {
    print ($value | to json --raw)
}

def shortcuts [] {
    let catalog = $env.SYSINIT_TY_SHORTCUTS?
    if $catalog == null { return [] }
    open --raw $catalog | from json --strict
}

def shortcut [args: list<string>] {
    let provider = $args.0?
    let name = $args.1?
    if $provider == null or $name == null {
        usage-error "usage: ty shortcut <provider> <name> [args...]"
    }
    let entry = shortcuts | where provider == $provider | where name == $name | first 1 | get 0?
    if $entry == null { usage-error $"Unknown shortcut ($provider) ($name). See ty shortcuts." }

    let command = $entry.command.0
    if (which $command | is-empty) {
        error make {msg: $"Shortcut ($provider) ($name) requires ($command) on PATH"}
    }
    let native = $args | skip 2
    let arguments = if $native.0? == '--context' {
        if $native.1? == null { usage-error '--context requires a hex-encoded JSON object' }
        let context = $native.1 | decode hex | decode utf-8 | from json --strict
        (shortcut-context $entry $context) ++ ($native | skip 2)
    } else {
        $native
    }
    let separator = if $entry.forwardSeparator? == false {
        $arguments | enumerate | where item == '--' | get 0.index?
    }
    let invocation = if $separator != null {
        ($arguments | take $separator) ++ ($arguments | skip ($separator + 1))
    } else {
        $arguments
    }
    let pane_command = $entry.paneCommand?
    let payload = if $pane_command == null {
        []
    } else {
        let executable = $pane_command.0
        let binary = which $executable | where type == external | first 1 | get 0.path?
        if $binary == null {
            error make {msg: $"Shortcut ($provider) ($name) requires ($executable) on PATH"}
        }
        [-- $binary] ++ ($pane_command | skip 1)
    }
    exec $command ...($entry.command | skip 1) ...$invocation ...$payload
}

def shortcut-context [entry: record, context: record] {
    let pane = $context.address
    if $pane !~ '^(\d+|pane:[0-9a-f]{64}:\d+)$' { usage-error 'Expected a pane ID or scoped pane address' }
    let target = match $entry.paneFlag? {
        null => { usage-error 'This shortcut does not accept pane context' }
        '' => { [$pane] }
        $flag => { [$flag $pane] }
    }
    let directory = $context.cwd | path expand --strict
    let fullscreen = if $entry.fullscreen? != false and $context.fullscreen? == true { [--fullscreen] } else { [] }
    let file = if $context.path? != null {
        if $entry.pathPrompt? == null { usage-error 'This shortcut does not accept a file' }
        cd $directory
        [
            '--'
            ($context.path | path expand --strict)
        ]
    } else {
        []
    }
    $target ++ [--cwd $directory] ++ $fullscreen ++ $file
}

def --env address-mux [] {
    let socket = wezterm-socket
    let identity = wezterm-mux-identity $socket

    if $identity == null {
        error make {msg: "Pane addresses require a live local WezTerm mux socket"}
    }

    $env.WEZTERM_UNIX_SOCKET = $socket
    [$socket $identity] | to json --raw | hash sha256
}

def --env pane-id [value: string] {
    if $value =~ '^[0-9]+$' { return $value }

    let address = $value | parse --regex '^pane:(?<mux>[0-9a-f]{64}):(?<id>[0-9]+)$' | get 0?
    if $address == null { usage-error "expected a numeric pane ID or an address from ty" }

    if $address.mux != (address-mux) {
        error make {msg: "Pane address belongs to a different or restarted WezTerm mux"}
    }

    $address.id
}

def list-sessions [] {
    let raw = (
        try { call sy [list --format json] } catch {|error| error make {msg: $"list seshy sessions: ($error.msg)"} }
    )

    try {
        $raw | from json | default []
    } catch {
        error make {msg: "decode seshy session list"}
    }
}

def list-mux [command: string, object: string] {
    let raw = (
        try {
            call wezterm [cli --no-auto-start $command --format json]
        } catch {|error|
            error make {msg: $"list WezTerm ($object): ($error.msg)"}
        }
    )

    try {
        $raw | from json | default []
    } catch {
        error make {msg: $"decode WezTerm ($object) list"}
    }
}

def list-panes [] {
    list-mux list panes
}

def addressed-panes [] {
    let mux = address-mux
    list-panes | each {|pane| $pane | insert address $"pane:($mux):($pane.pane_id)" }
}

def session [args: list<string>] {
    if ($args | length) != 2 or ($args.0 not-in [open switch launch]) {
        usage-error "usage: ty session open|switch|launch <session-id-or-name>"
    }

    let action = $args.0
    let target = $args.1 | str trim

    if ($target | is-empty) {
        usage-error "session id or name cannot be empty"
    }

    let raw = (
        try {
            call sy [open $target --format json]
        } catch {|error|
            error make {msg: $"resolve seshy open plan: ($error.msg)"}
        }
    )

    let plan = (
        try {
            $raw | from json
        } catch {
            error make {msg: "decode seshy open plan"}
        }
    )

    if ($plan.version? | default "") != "seshy.open/v1" {
        error make {msg: $"unsupported seshy open plan version \"($plan.version? | default '')\""}
    }

    let id = $plan.id? | default ""

    if not ($id | str starts-with "seshy:") or ($id | str replace "seshy:" "" | is-empty) {
        error make {msg: $"invalid seshy session id \"($id)\""}
    }

    let cwd = $plan.cwd? | default ""

    if not ($cwd | str starts-with "/") {
        error make {msg: $"seshy open plan cwd must be absolute: \"($cwd)\""}
    }

    let environment = $plan.environment? | default {}

    for entry in ($environment | transpose key value) {
        if ($entry.key !~ '^[A-Za-z_][A-Za-z0-9_]*$') or ($entry.value | str contains (char nul)) {
            error make {msg: $"invalid environment entry \"($entry.key)\""}
        }
    }

    let command = $plan.command? | default []

    if ($command | any {|arg| $arg | str contains (char nul) }) {
        error make {msg: "seshy open plan command contains a null byte"}
    }

    let workspace = $id | str replace "seshy:" ""

    if $action == "switch" {
        let existing = list-panes | where workspace == $workspace | get -o 0.pane_id

        if $existing != null {
            try {
                call wezterm [
                    cli
                    --no-auto-start
                    activate-pane
                    --pane-id
                    ($existing | into string)
                ]
            } catch {|error|
                error make {msg: $"switch to WezTerm session \"($id)\": ($error.msg)"}
            }

            emit {
                version: $version
                action: "session.switch"
                session_id: $id
                workspace: $workspace
                cwd: $cwd
                pane_id: ($existing | into string)
                opened: false
            }

            return
        }
    }

    # A plan environment is applied through env so the shell or command inherits it.
    let launched = if ($environment | is-empty) {
        $command
    } else {
        let assignments = (
            $environment
            | transpose key value
            | sort-by key
            | each {|e| $"($e.key)=($e.value)" }
        )

        let program = if ($command | is-empty) {
            [
                (login-shell)
                "-l"
            ]
        } else {
            $command
        }

        [
            (tool env)
        ] ++ $assignments ++ $program
    }

    let window = [--workspace $workspace --cwd $cwd] ++ (if ($launched | is-empty) { [] } else { ["--"] ++ $launched })

    # Starting a second GUI can attach it to the same persistent mux.
    if $action == "launch" and (wezterm-socket) == "" {

        # The GUI outlives this command and must not hold its output pipes.
        try { ^/bin/sh -c '"$@" </dev/null >/dev/null 2>&1 &' sh (tool wezterm) start ...$window } catch {|error| error make {msg: $"launch WezTerm session \"($id)\": ($error.msg)"} }

        emit {
            version: $version
            action: "session.launch"
            session_id: $id
            workspace: $workspace
            cwd: $cwd
            opened: true
        }

        return
    }

    let spawned = (
        try {
            call wezterm ([cli --no-auto-start spawn --new-window] ++ $window)
            | str trim
        } catch {|error|
            error make {msg: $"open WezTerm session \"($id)\": ($error.msg)"}
        }
    )

    if $spawned !~ '^[0-9]+$' {
        error make {msg: $"WezTerm returned invalid pane id: \"($spawned)\""}
    }

    let result = {
        version: $version
        action: $"session.($action)"
        session_id: $id
        workspace: $workspace
        cwd: $cwd
        opened: true
    }
    emit (
        if $action == "launch" {
            $result
        } else {
            $result | insert pane_id $spawned
        }
    )
}

def login-shell [] {
    let shell = $env.SHELL? | default ""

    if ($shell | str starts-with "/") { $shell } else if $nu.os-info.name == "macos" { "/bin/zsh" } else { "/bin/sh" }
}

def split [args: list<string>, spawn: bool, --run] {
    mut pane = ""

    mut direction = ""

    mut cwd = ""

    mut percent = ""

    mut command = []

    mut index = 0

    while $index < ($args | length) {
        let arg = $args | get $index

        if $arg in [--direction --cwd --percent] {
            $index += 1

            if $index >= ($args | length) {
                usage-error $"($arg) requires a value"
            }

            let value = $args | get $index

            match $arg {
                "--direction" => { $direction = $value }
                "--cwd" => { $cwd = $value }
                "--percent" => {
                    if $value !~ '^[1-9][0-9]?$' { usage-error "--percent must be an integer from 1 to 99" }

                    $percent = $value
                }
            }
        } else if $arg == "--" {
            $command = ($args | skip ($index + 1))

            break
        } else if ($arg | str starts-with "-") or ($pane | is-not-empty) {
            usage-error $"unexpected split argument \"($arg)\""
        } else {
            $pane = $arg
        }

        $index += 1
    }

    let pane = if $run {
        $pane | default --empty ($env.WEZTERM_PANE? | default '')
    } else {
        $pane
    }
    if $run and $pane == '' { usage-error 'Provide a pane ID or run from WezTerm' }
    let pane = pane-id $pane
    let direction = if $run {
        $direction | default --empty (if $percent == '' { 'float' } else { 'down' })
    } else {
        $direction
    }
    let cwd = if $run {
        $cwd | default --empty $env.PWD
    } else {
        $cwd
    }
    let percent = if $run and $direction != float {
        $percent | default --empty '35'
    } else {
        $percent
    }
    let command = $command

    let placement = match $direction {
        left => "--left"
        right => "--right"
        down => "--bottom"
        up => "--top"
        float => "--floating-pane"
        _ => { usage-error "--direction must be left, right, down, up, or float" }
    }

    if $direction == float and ($percent | is-not-empty) { usage-error "--percent applies only to tiled splits" }

    if ($cwd | is-not-empty) and not ($cwd | str starts-with "/") { usage-error "--cwd must be an absolute path" }

    if $spawn and ($command | is-empty) { usage-error "pane spawn requires a command after --" }

    if (not $spawn) and ($command | is-not-empty) { usage-error "pane split does not accept a command; use pane spawn" }

    if ($command | any {|arg| $arg | str contains (char nul) }) { usage-error "command contains a null byte" }

    # The mux cannot add a float to a zoomed tab. A sibling tab preserves the
    # user's zoom and closes back to the origin when the review exits.
    let placement_args = if $direction == float {
        let panes = list-panes
        let origin = $panes | where {|row| ($row.pane_id | into string) == $pane } | get -o 0
        if $origin.tab_id? != null and ($panes | any {|row| $row.tab_id? == $origin.tab_id and $row.is_zoomed? == true }) {
            []
        } else {
            if $origin.is_active? == false {
                call wezterm [cli --no-auto-start activate-pane --pane-id $pane] | ignore
            }
            [$placement]
        }
    } else {
        [$placement]
    }
    let wez = (
        [cli --no-auto-start (if $direction == float { "spawn" } else { "split-pane" }) --pane-id $pane] ++ $placement_args
        ++ (if ($percent | is-empty) { [] } else { [--percent $percent] })
        ++ (if ($cwd | is-empty) { [] } else { [--cwd $cwd] })
        ++ (if ($command | is-empty) { [] } else { ["--"] ++ $command })
    )

    let created = (
        try {
            call wezterm $wez | str trim
        } catch {|error|
            error make {msg: $"split pane ($pane): ($error.msg)"}
        }
    )

    if $created !~ '^[0-9]+$' { error make {msg: $"WezTerm returned invalid pane id: \"($created)\""} }

    emit {
        version: $version
        action: (if $spawn { "pane.spawn" } else { "pane.split" })
        pane_id: $created
    }
}

def send [args: list<string>] {
    let submit = ($args | get -o 0) == "--submit"

    let rest = if $submit {
        $args | skip 1
    } else {
        $args
    }

    if ($rest | is-empty) { usage-error "usage: ty pane send [--submit] <pane-id> [text...]" }

    let pane = (pane-id $rest.0)

    # A script's main does not receive piped stdin as $in, but an external command inherits it.
    let text = if ($rest | length) > 1 {
        $rest | skip 1 | str join " "
    } else {
        ^cat
    }

    if ($text | is-empty) { usage-error "text is empty" }

    try {
        (call
            wezterm
            [cli --no-auto-start send-text --pane-id $pane]
            $text
        )
    } catch {|error|
        error make {msg: $"send text to pane ($pane): ($error.msg)"}
    }

    if $submit {
        try {
            call wezterm [
                cli
                --no-auto-start
                send-text
                --no-paste
                --pane-id
                $pane
                "\r"
            ]
        } catch {|error|
            error make {msg: $"submit text to pane ($pane): ($error.msg)"}
        }
    }

    emit {version: $version, action: "pane.send", pane_id: $pane}
}

def pane-text [id: string, --timeout: duration = 15sec] {
    try {
        call wezterm [cli --no-auto-start get-text --pane-id $id] --timeout $timeout
    } catch {|error|
        error make {msg: $"read pane ($id): ($error.msg)"}
    }
}

def wait-for-text [args: list<string>] {
    let limit = match ($args | length) {
        2 => { 10sec }
        4 if $args.2 == '--timeout' => {
            try {
                $args.3 | into duration
            } catch {
                usage-error 'expected a timeout such as 5sec or 1min'
            }
        }
        _ => { usage-error 'usage: ty pane wait <pane-id> <text> [--timeout <duration>]' }
    }

    let id = pane-id $args.0
    let needle = $args.1

    if ($needle | is-empty) or $limit <= 0sec { usage-error 'pane wait requires text and a positive timeout' }

    let deadline = (date now) + $limit

    loop {
        let remaining = $deadline - (date now)

        if $remaining <= 0sec {
            error make {msg: $"Timed out waiting for text in pane ($id)."}
        }

        if (pane-text $id --timeout $remaining | str contains $needle) {
            emit {
                version: $version
                action: 'pane.wait'
                pane_id: $id
                matched: $needle
            }

            return
        }

        sleep ([
            $remaining
            150ms
        ] | math min)
    }
}

def pane [args: list<string>] {
    if ($args | is-empty) { usage-error "expected pane subcommand: split, spawn, read, wait, send, focus, or close" }

    let rest = $args | skip 1

    match $args.0 {
        "center" => { open-center $rest }
        "split" => { split $rest false }
        "spawn" => { split $rest true }
        "run" => { split $rest true --run }
        "read" => {
            if ($rest | length) != 1 { usage-error "usage: ty pane read <pane-id>" }

            let id = pane-id $rest.0
            print --no-newline (pane-text $id)
        }
        "address" | "context" | "publish" => {
            let action = $args.0
            let to_tty = $action == "publish" and $rest.0? == '--tty'
            let rest = if $to_tty {
                $rest | skip 1
            } else {
                $rest
            }
            if ($rest | length) > 1 { usage-error $"usage: ty pane ($action) [pane-id-or-address]" }
            let id = $rest.0? | default ($env.WEZTERM_PANE? | default "")
            if $id == "" { usage-error "provide a pane ID or run this command from a WezTerm pane" }

            let target = pane-id $id
            let found = addressed-panes | where {|item| ($item.pane_id | into string) == $target } | get 0?
            if $found == null { error make {msg: $"No live WezTerm pane ($target)"} }
            if $action == "publish" {
                let value = $found.address | encode base64
                let sequence = $"(ansi -o $'1337;SetUserVar=SYSINIT_PANE_ADDRESS=($value)')(char bel)"
                if $to_tty {
                    let tty = $found.tty_name?
                    if $tty != null and $tty =~ '^/dev/(ttys[0-9]+|pts/[0-9]+)$' and ((^test -c $tty | complete).exit_code == 0) {
                        $sequence | save --raw --force $tty
                    }
                } else {
                    print --no-newline $sequence
                }
                return
            }

            let result = {
                version: $version
                action: $"pane.($action)"
                pane_id: $target
                address: $found.address
            }
            emit (
                if $action == "context" {
                    $result | insert pane $found
                } else {
                    $result
                }
            )
        }
        "wait" => { wait-for-text $rest }
        "send" => { send $rest }
        "present" => {
            if ($rest | length) != 3 { usage-error 'usage: ty pane present <host> <pane-address> <workspace>' }
            let host = $rest.0
            let address = $rest.1
            let workspace = $rest.2
            if $host !~ '^[a-zA-Z0-9][a-zA-Z0-9.-]*$' or $address !~ '^pane:[0-9a-f]{64}:\d+$' {
                usage-error 'Expected a host alias and scoped pane address'
            }
            let directory = $env.HOME | path join .local state wezterm
            mkdir $directory
            let temporary = mktemp --tmpdir-path $directory
            let expires = (date now | format date '%s' | into int) + 10
            {
                host: $host
                address: $address
                workspace: $workspace
                expires: $expires
            } | to json --raw | save --force $temporary
            mv --force $temporary ($directory | path join focus-request.json)
            emit {
                version: $version
                action: 'pane.present'
                host: $host
                address: $address
            }
        }
        "focus" | "close" => {
            let action = $args.0

            if ($rest | length) != 1 { usage-error $"usage: ty pane ($action) <pane-id>" }

            let pane = (pane-id $rest.0)
            let command = if $action == "close" { "kill-pane" } else { "activate-pane" }

            try {
                call wezterm [cli --no-auto-start $command --pane-id $pane]
            } catch {|error|
                error make {msg: $"($action) pane ($pane): ($error.msg)"}
            }

            emit {
                version: $version
                action: $"pane.($action)"
                pane_id: $pane
            }
        }
        $other => { usage-error $"unknown pane command \"($other)\"" }
    }
}

def open-center [args: list<string>] {
    mut positional = []
    mut cwd = ""
    mut fullscreen = false
    mut index = 0
    while $index < ($args | length) {
        match ($args | get $index) {
            "--cwd" => {
                $index += 1
                $cwd = $args | get -o $index | default ""
                if $cwd == "" { usage-error "--cwd requires a path" }
            }
            "--fullscreen" => { $fullscreen = true }
            $arg => { $positional = $positional | append $arg }
        }
        $index += 1
    }
    if ($positional | length) > 1 { usage-error "usage: ty pane center [pane-id-or-address]" }
    let source = pane-id ($positional.0? | default ($env.WEZTERM_PANE? | default ""))
    let panes = addressed-panes
    let origin = $panes | where {|row| ($row.pane_id | into string) == $source } | first 1 | get 0?
    if $origin == null { error make {msg: "The originating pane is no longer live."} }

    let title = $"Agent Command Center · pane ($source)"
    let existing = $panes | where {|row| $row.tab_id == $origin.tab_id and $row.title? == $title } | first 1 | get 0?
    if $existing != null {
        call wezterm [
            cli
            --no-auto-start
            activate-pane
            --pane-id
            ($existing.pane_id | into string)
        ] | ignore
        return
    }
    if ($origin.title? | default "" | str starts-with "Agent Command Center · pane ") { return }

    let cwd = $cwd | default --empty $env.PWD
    let sizing = if $fullscreen { [--fullscreen] } else { [] }
    let binary = which task-board | where type == external | first 1 | get 0.path?
    if $binary == null { error make {msg: "task-board is required to open the command center."} }
    split (
        [$origin.address --direction float] ++ [
            --cwd
            $cwd
            --
            $binary
            --center
            --origin
            $origin.address
            --title
            $title
        ] ++ $sizing
    ) true
}

def --wrapped main [...args: string] {
    if ($args | is-empty) or ($args.0 in [--help -h help]) {
        print --no-newline $usage

        return
    }

    try {
        match $args.0 {
            "catalog" => {
                emit {
                    version: $version
                    sessions: (list-sessions)
                    panes: (list-panes)
                }
            }
            "sessions" => {
                emit {
                    version: $version
                    sessions: (list-sessions)
                }
            }
            "panes" => {
                let panes = if $args.1? == "--addresses" { addressed-panes } else { list-panes }
                emit {version: $version, panes: $panes}
            }
            "clients" => {
                emit {
                    version: $version
                    clients: (list-mux list-clients clients)
                }
            }
            "shortcuts" => {
                emit {
                    version: $version
                    shortcuts: (shortcuts | select provider name title)
                }
            }
            "shortcut" => { shortcut ($args | skip 1) }
            "session" => { session ($args | skip 1) }
            "pane" => { pane ($args | skip 1) }
            $other => { usage-error $"unknown command \"($other)\"" }
        }
    } catch {|error|
        print -e $"ty: ($error.msg)"

        exit (if ($error.details?.help? | default "") == "usage" { 2 } else { 1 })
    }
}
