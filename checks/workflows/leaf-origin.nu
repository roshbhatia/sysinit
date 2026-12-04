use std/assert

def main [source: path] {
    let root = mktemp --directory | path expand --strict
    let address = 'pane:fixture:42'
    let pane = {
        pane: {pane_id: 42, tty_name: /dev/pts/7}
    }
    let origin = {
        agent: codex
        session: first
        pid: '71'
        tty: 'pts/7'
    }
    let hook = {
        pane_id: 42
        tty: /dev/pts/7
        agent: codex
        session_id: first
    }
    let prompt = "First line\n$(literal)\nWhich value?"
    let sent = $root | path join sent
    let processes = $root | path join processes
    let sessions = $root | path join sessions
    let sender = $source | path join leaf-send.nu
    let programs = {
        ps: 'cat "$PROCESSES"'
        agent-sessions: 'cat "$SESSIONS"'
        ty: 'case "$2" in context) test "$3" = "$ADDRESS" && cat "$PANE" ;; send) test "$3" = --submit && test "$4" = "$ADDRESS" && cat > "$SENT" && exit "${SEND_EXIT:-0}" ;; esac'
    }
    for program in ($programs | transpose name body) {
        let file = $root | path join $program.name
        $"#!/bin/sh\nset -eu\n($program.body)\n" | save $file
        chmod +x $file
    }
    let context = $root | path join pane
    $pane | to json | save $context
    {
        discovery_state: fresh
        agents: [$hook]
    } | to json | save $sessions
    with-env {
        PATH: ($env.PATH | prepend $root)
        SYSINIT_LEAF_ORIGIN: ($origin | to json --raw)
        ADDRESS: $address
        PANE: $context
        SENT: $sent
        PROCESSES: $processes
        SESSIONS: $sessions
        XDG_STATE_HOME: $root
    } {
        '71 71 71 /bin/codex' | save $processes
        let result = $prompt | ^$nu.current-exe -n $sender $address | complete
        assert equal $result.exit_code 0 $result.stderr
        assert equal ($result.stdout | str trim) codex
        assert equal (open --raw $sent) $prompt
        rm $sent
        for change in [shell restarted switched closed unavailable] {
            let pid = if $change == restarted { 72 } else { 71 }
            let process = if $change == shell { '/bin/nu' } else { '/bin/codex' }
            $"($pid) ($pid) ($pid) ($process)" | save --force $processes
            let agents = if $change == switched { [($hook | update session_id second)] } else { [$hook] }
            let discovery = if $change == unavailable { 'unavailable' } else { 'fresh' }
            {discovery_state: $discovery, agents: $agents} | to json | save --force $sessions
            let target = if $change == closed { 'pane:expired:42' } else { $address }
            let result = $prompt | ^$nu.current-exe -n $sender $target | complete
            assert ($result.exit_code != 0) $change
            assert not ($sent | path exists)
        }

        '91 91 91 /bin/opencode' | save --force $processes
        let directory = $root | path join opencode foreground
        mkdir $directory
        let route = $directory | path join '91'
        'tab-a' | save $route
        let open_code = {agent: opencode, session: 'tab-a', pid: '91', tty: 'pts/7'}
        with-env {SYSINIT_LEAF_ORIGIN: ($open_code | to json --raw)} {
            let result = $prompt | ^$nu.current-exe -n $sender $address | complete
            assert equal $result.exit_code 0 $result.stderr
            assert equal (open --raw $sent) $prompt
            rm $sent
            with-env {SEND_EXIT: '17'} {
                assert (($prompt | ^$nu.current-exe -n $sender $address | complete).exit_code != 0)
            }
            rm $sent
            'tab-b' | save --force $route
            assert (($prompt | ^$nu.current-exe -n $sender $address | complete).exit_code != 0)
            assert not ($sent | path exists)
        }
    }
}
