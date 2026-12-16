# Drives the ty script against stub sy and wezterm executables that log their argv.
def main [script: path, nuwez_module: path] {
    let root = (mktemp -d)
    let log = $root | path join "calls.log"
    let socket = $root | path join "mux.sock"
    touch $socket

    let stub = {|name, body|
        let path = $root | path join $name

        $"#!/bin/sh\nprintf '%s\\n' \"($name) $*\" >> '($log)'\n($body)\n" | save $path

        chmod +x $path

        $path
    }

    let plan = $root | path join "plan.json"

    '{"version":"seshy.open/v1","id":"seshy:feature","cwd":"/repo","command":[],"environment":{}}' | save $plan

    let sy = (do $stub sy ([
        'case "$1" in'
        '  list) echo "[{\"id\":\"seshy:feature\"}]";;'
        $'  open) if [ "$2" = bad ]; then echo "{\\"version\\":\\"other\\"}"; else cat "($plan)"; fi;;'
        'esac'
    ] | str join "\n"))

    let wezterm = (do $stub wezterm ([
        'case "$*" in'
        '  *"list --format json"*) if [ -n "$TY_TEST_PANES" ]; then printf "%s\n" "$TY_TEST_PANES"; else echo "[{\"pane_id\":7,\"workspace\":\"feature\"}]"; fi;;'
        '  *spawn*) if [ "$TY_TEST_FAIL_SPAWN" = 1 ]; then echo "mux unavailable" >&2; exit 1; fi; echo 41;;'
        '  *split-pane*) echo 42;;'
        '  *get-text*) printf "raw\\ntext";;'
        '  *activate-pane*"--pane-id 99"*) echo "no such pane" >&2; exit 1;;'
        '  *send-text*) cat > /dev/null;;'
        'esac'
    ] | str join "\n"))

    let ty = {|args|
        with-env {SYSINIT_TY_SY: $sy SYSINIT_TY_WEZTERM: $wezterm SYSINIT_TY_ENV: "/usr/bin/env" WEZTERM_UNIX_SOCKET: $socket} { ^nu --no-config-file $script ...$args | complete }
    }

    let calls = {
        open $log | lines
    }

    let reset = {
        "" | save --force $log
    }

    let check = {|condition, message|
        if not $condition { error make {msg: $"ty: ($message)"} }
    }

    do $reset

    let catalog = (do $ty [catalog])

    do $check (
        $catalog.exit_code == 0 and ($catalog.stdout | from json) == {
            version: "sysinit.ty/v1"
            sessions: [
                {id: "seshy:feature"}
            ]
            panes: [
                {pane_id: 7, workspace: feature}
            ]
        }
    ) $"catalog output ($catalog)"

    do $reset

    let sessions = (do $ty [sessions])

    do $check (
        (
            $sessions.stdout
            | from json
            | get sessions
            | length
        ) == 1 and (do $calls | all {|c| $c | str starts-with "sy " })
    ) "sessions contacted wezterm"

    do $reset

    let opened = (do $ty [session open feature])

    do $check (
        ($opened.stdout | from json) == {
            version: "sysinit.ty/v1"
            action: "session.open"
            session_id: "seshy:feature"
            workspace: feature
            cwd: "/repo"
            pane_id: "41"
            opened: true
        }
    ) $"open result ($opened)"

    do $check (
        (do $calls | last) == "wezterm cli --no-auto-start spawn --new-window --workspace feature --cwd /repo"
    ) "open spawned with the wrong arguments"

    do $reset
    let launched = do $ty [session launch feature]
    do $check (
        $launched.exit_code == 0 and ($launched.stdout | from json | get action) == "session.launch"
        and (do $calls | last) == "wezterm cli --no-auto-start spawn --new-window --workspace feature --cwd /repo"
        and not (do $calls | any {|c| $c | str starts-with "wezterm start" })
    ) "launch did not reuse the existing mux"

    do $reset
    let unavailable = with-env {TY_TEST_FAIL_SPAWN: "1"} { do $ty [session launch feature] }
    do $check (
        $unavailable.exit_code == 1 and ($unavailable.stderr | str contains "mux unavailable")
        and not (do $calls | any {|c| $c | str starts-with "wezterm start" })
    ) "launch retried a failed mux spawn by starting another GUI"

    do $reset

    let invalid = (do $ty [session open bad])

    do $check (
        $invalid.exit_code == 1 and not (do $calls | any {|c| $c | str contains spawn })
    ) "an unsupported plan spawned a window"

    do $reset

    let switched = (do $ty [session switch feature])

    do $check (
        ($switched.stdout | from json | get pane_id) == "7" and (
            do $calls
            | any {|c| $c == "wezterm cli --no-auto-start activate-pane --pane-id 7" }
        )
    ) $"switch result ($switched)"

    do $reset

    let sent = "typed text" | do $ty [pane send 3]

    do $check (
        ($sent.stdout | from json) == {version: "sysinit.ty/v1", action: "pane.send", pane_id: "3"} and not (do $calls | any {|c| $c | str contains "--no-paste" })
    ) $"send without submit ($sent)"

    do $reset

    let submitted = (do $ty [
        pane
        send
        --submit
        3
        hello
        world
    ])

    # `lines` drops a trailing carriage return, so check the raw log for it.
    do $check (
        (
            do $calls
            | last
            | str starts-with "wezterm cli --no-auto-start send-text --no-paste --pane-id 3"
        ) and (open --raw $log | str contains "--pane-id 3 \r")
    ) "submit did not press Enter"

    let address = do $ty [pane address 7] | get stdout | from json | get address
    let context = do $ty [pane context $address] | get stdout | from json
    (do
        $check
        ($context.pane.pane_id == 7 and $context.pane.address == $address)
        'pane context returned a different pane'
    )
    let advertised = do $ty [pane publish $address]
    do $check (
        $advertised.exit_code == 0 and $advertised.stdout == $"(char --unicode '001b')]1337;SetUserVar=SYSINIT_PANE_ADDRESS=($address | encode base64)(char bel)"
    ) 'pane published a different address'
    let discovered = do $ty [panes --addresses] | get stdout | from json | get panes.0.address
    (do
        $check
        ($address == $discovered and $address =~ '^pane:[0-9a-f]{64}:7$')
        'pane addressing disagrees with discovery'
    )

    do $reset
    let addressed_read = do $ty [pane read $address]
    do $check (
        $addressed_read.stdout == "raw\ntext" and (do $calls | last) == 'wezterm cli --no-auto-start get-text --pane-id 7'
    ) 'address did not resolve to the intended pane'

    mv $socket ($root | path join "previous.sock")
    touch $socket
    do $reset
    let rejected = do $ty [pane close $address]
    (do
        $check
        ($rejected.exit_code == 1 and (do $calls | is-empty))
        'address from replaced socket reached WezTerm'
    )

    let read = (do $ty [pane read 5])

    (do
        $check
        ($read.stdout == "raw\ntext")
        $"read altered the pane text: ($read.stdout)"
    )

    let matched = do $ty [
        pane
        wait
        5
        raw
        --timeout
        '1sec'
    ]

    (do
        $check
        ($matched.exit_code == 0 and ($matched.stdout | from json | get matched) == raw)
        'pane wait did not match the literal'
    )

    let missing = do $ty [
        pane
        wait
        5
        absent
        --timeout
        '200ms'
    ]

    (do
        $check
        ($missing.exit_code != 0 and ($missing.stderr | str contains 'Timed out'))
        'pane wait did not time out'
    )

    do $reset

    let split = (do $ty [
        pane
        split
        5
        --direction
        right
        --cwd
        /tmp
    ])

    do $check (
        ($split.stdout | from json) == {version: "sysinit.ty/v1", action: "pane.split", pane_id: "42"} and (do $calls | last) == "wezterm cli --no-auto-start split-pane --pane-id 5 --right --cwd /tmp"
    ) $"split ($split)"

    do $reset

    let spawned = (do $ty [
        pane
        spawn
        5
        --direction
        down
        --percent
        '45'
        --
        echo
        "two words"
    ])

    do $check (
        (do $calls | last) == "wezterm cli --no-auto-start split-pane --pane-id 5 --bottom --percent 45 -- echo two words" and ($spawned.stdout | from json | get action) == "pane.spawn"
    ) $"spawn ($spawned)"

    let ran = with-env {WEZTERM_PANE: '5'} { do $ty [pane run -- echo 'two words'] }
    do $check (
        $ran.exit_code == 0 and (do $calls | last) == $"wezterm cli --no-auto-start spawn --pane-id 5 --floating-pane --cwd ($env.PWD) -- echo two words"
    ) $"run with default placement ($ran)"

    for placement in [
        {direction: left, command: 'split-pane --pane-id 5 --left'}
        {direction: up, command: 'split-pane --pane-id 5 --top'}
        {direction: float, command: 'spawn --pane-id 5 --floating-pane'}
    ] {
        let created = do $ty [
            pane
            spawn
            5
            --direction
            $placement.direction
            --
            echo
            hello
        ]

        do $check ($created.exit_code == 0) $created.stderr

        (do
            $check
            ((do $calls | last) == $"wezterm cli --no-auto-start ($placement.command) -- echo hello")
            $"placement ($placement.direction)"
        )
    }

    let zoomed = with-env {TY_TEST_PANES: '[{"pane_id":5,"tab_id":2},{"pane_id":8,"tab_id":2,"is_zoomed":true}]'} {
        do $ty [pane spawn 5 --direction float -- echo proof]
    }
    do $check (
        $zoomed.exit_code == 0 and (do $calls | last) == 'wezterm cli --no-auto-start spawn --pane-id 5 -- echo proof'
    ) 'preserve a zoomed sibling'

    for usage in [
        [pane read]
        [pane read -1]
        [pane focus x]
        [pane split 5 --direction upward]
        [
            pane
            split
            5
            --direction
            float
            --percent
            45
        ]
        [
            pane
            split
            5
            --direction
            right
            --percent
            100
        ]
        [
            pane
            split
            5
            --direction
            right
            --percent
        ]
        [pane spawn 5 --direction right]
        [session open]
        [nonsense]
    ] {
        let result = (do $ty $usage)

        (do
            $check
            ($result.exit_code == 2)
            $"($usage | str join ' ') exited ($result.exit_code), want 2"
        )
    }

    let operational = (do $ty [pane focus 99])

    do $check (
        $operational.exit_code == 1 and ($operational.stderr | str contains "no such pane")
    ) $"operational error ($operational)"

    do $stub ty $'exec "($nu.current-exe)" --no-config-file "($script)" "$@"' | ignore

    let import = $"use ($nuwez_module | to json --raw) *"

    let commands = ([
        $import
        'use std/assert'
        'assert equal (nuwez | get panes.0.pane_id) 7'
        'assert equal (nuwez pane read 7) "raw\ntext"'
        'assert (nuwez --help | str starts-with "ty:")'
    ] | str join '; ')

    let result = with-env {
        PATH: ($env.PATH | prepend $root)
        SYSINIT_TY_SY: $sy
        SYSINIT_TY_WEZTERM: $wezterm
        SYSINIT_TY_ENV: "/usr/bin/env"
    } {
        ^nu --no-config-file -c $commands | complete
    }

    do $check ($result.exit_code == 0) $"Nushell wrapper failed: ($result.stderr)"

    rm -rf $root

    print "ty passed"
}
