use std/assert

def main [script: path] {
    let script = $script | path expand --strict
    let root = mktemp --directory | path expand --strict
    let config = $root | path join config
    let bin = $root | path join bin
    let worktree = $root | path join 'working directory'

    mkdir ($config | path join sysinit) ($config | path join nushell) $bin $worktree

    touch ($config | path join nushell config.nu) ($config | path join nushell env.nu)

    try {
        let help = with-env {XDG_CONFIG_HOME: ($root | path join absent)} {
            ^$nu.current-exe --no-config-file $script --help | complete
        }

        assert equal $help.exit_code 0 $help.stderr
        assert ($help.stdout | str contains 'agents list')
        assert ($help.stdout | str contains 'agents info')
        assert ($help.stdout | str contains 'agents center')

        let fixture = '#!NU --no-config-file
def --wrapped main [...args: string] {
    if $args == [session check-transfer] and ($env.FIXTURE_PROTECTED_CHECKOUT? | default false) == "yes" {
        print --stderr "fixture protected checkout"
        exit 1
    }
    if $args == [--version] {
        if ($env.CURRENT_FILE | path basename) == "fixture-codex" {
            print --stderr "version probe failed"
            exit 2
        }
        print "fixture-pi 1.2.3"
        return
    }
    if "session.list" in $args {
        return ({data: [{id: untitled, location: {directory: $env.PWD}, time: {updated: 1764601200000}}]} | to json --raw)
    }
    if "session.get" in $args {
        return ({data: {id: session-1, title: "Fixture session", location: {directory: $env.PWD}, time: {updated: 1764601200000}}} | to json --raw)
    }
    if $args == [--standalone session list --format json --max-count "5"] {
        return ([{id: session-1, title: "Fixture session", updated: 1764601200000}] | to json --raw)
    }
    {args: $args, cwd: $env.PWD} | to json --raw
}'

        for command in [fixture-pi fixture-codex agents-threads task-board ere] {
            $fixture | str replace NU $nu.current-exe | save ($bin | path join $command)

            chmod +x ($bin | path join $command)
        }

        let local_address = $'pane:(("a" | fill --character "a" --width 64)):7'
        let remote_address = $'pane:(("b" | fill --character "b" --width 64)):7'
        let attention_fixture = '#!NU --no-config-file
def --wrapped main [...args: string] {
    let local_pane = {pane_id: 7, tty_name: "/dev/pts/7", address: $env.LOCAL_ADDRESS, workspace: project}
    let remote_pane = {pane_id: 7, tty_name: "/dev/pts/8", address: $env.REMOTE_ADDRESS, workspace: "remote workspace"}
    let report = {|pane, agent, status, workspace|
        let checkout = if $env.FIXTURE_PANE_SWITCH? != null and ($env.FIXTURE_PANE_SWITCH | path exists) { "/other" } else { "/selected" }
        {discovery_state: fresh, agents: [($pane | select pane_id | merge {agent: $agent, status: $status, repo: $checkout, session_id: fixture-thread, tty: $pane.tty_name, workspace: $workspace})]}
        | to json --raw | print
    }
    if ($args | is-empty) {
        do $report $local_pane pi done project
    } else if $args == [pane read $env.LOCAL_ADDRESS] {
        if $env.FIXTURE_PANE_SWITCH? != null { touch $env.FIXTURE_PANE_SWITCH }
        print "synthetic terminal capture"
    } else if $args == [panes --addresses] {
        {panes: [$local_pane]} | to json --raw | print
    } else if $args.1? == present or (($args | last) | str contains "ty pane focus") {
        ($args | to json --raw) + "\n" | save --append $env.ATTENTION_LOG
    } else if $args.5? == arrakis {
        do $report $remote_pane codex waiting remote
        {panes: [$remote_pane]} | to json --raw | print
    } else {
        exit 255
    }
}'

        for command in [agent-sessions ssh ty] {
            let path = $bin | path join $command
            $attention_fixture | str replace NU $nu.current-exe | save $path
            chmod +x $path
        }

        {
            favorites: [missing codex]
            localOnlyRepositories: [org/work]
            agents: [
                {
                    name: pi
                    label: Pi
                    command: fixture-pi
                    sessionProvider: opencode-cli
                    launch: {
                        resumeArgs: [--resume]
                        cloud: {
                            browse: [agents --cloud]
                            resume: [resume --cloud]
                            followup: [
                                exec
                                resume
                                --cloud
                                --
                                '{session}'
                                '{prompt}'
                            ]
                            submit: [
                                exec
                                --cloud
                                --json
                                --env
                                '{environment}'
                                --
                                '{prompt}'
                            ]
                            environment: '--env'
                            sessionPattern: '^session-[0-9]+$'
                            attachURLPattern: '(?i)^(https?://)?claude[.]ai/code([/?#][^[:space:]]*)?$'
                        }
                        remoteControlScope: host
                        remoteControl: {
                            pair: [remote-control pair]
                            stop: [remote-control stop]
                        }
                    }
                }
                {name: missing, label: Missing, command: fixture-missing-agent}
                {name: codex, label: Codex, command: fixture-codex}
            ]
        } | to json | save ($config | path join sysinit agents.json)

        let log = $root | path join attention.log
        with-env {
            XDG_CONFIG_HOME: $config
            PATH: ($env.PATH | prepend $bin)
            LOCAL_ADDRESS: $local_address
            REMOTE_ADDRESS: $remote_address
            ATTENTION_LOG: $log
        } {
            cd $worktree
            let available = ^$nu.current-exe --no-config-file $script list | from json --strict
            assert equal ($available | get name) [codex pi]
            let all = ^$nu.current-exe --no-config-file $script list --all | from json --strict
            assert equal ($all | get name) [missing codex pi]
            assert equal ($all | get available) [false true true]
            assert equal ($all | columns) [name label command available]
            let details = ^$nu.current-exe --no-config-file $script list --details | from json --strict
            assert equal ($details | where name == pi | get 0.launch.resumeArgs) [--resume]

            let info = ^$nu.current-exe --no-config-file $script info --json | from json --strict
            assert equal $info.schema 'sysinit.agents-info/v1'
            assert equal ($info.harnesses | get name) [missing codex pi]
            assert equal ($info.harnesses | get runtime.state) [unavailable failed reported]
            assert equal ($info.harnesses | get runtime.exit_code) [null 2 0]
            assert equal $info.history null
            assert equal ($info.live.agents | get agent) [pi]

            let pi = ^$nu.current-exe --no-config-file $script info fixture-pi --json | from json --strict
            assert equal ($pi.harnesses | get name) [pi]
            assert equal $pi.harnesses.0.runtime.executable ($bin | path join fixture-pi)
            assert equal $pi.harnesses.0.runtime.version 'fixture-pi 1.2.3'
            assert equal $pi.harnesses.0.launch.resumeArgs [--resume]
            assert equal $pi.live.hosts [{host: local, state: fresh}]
            assert equal ($pi.live.agents | get address) [$local_address]
            assert equal $pi.history.state reported
            assert equal $pi.history.sessions.0.id session-1

            let overview = ^$nu.current-exe --no-config-file $script info
            assert ($overview | str contains 'Harness')
            assert ($overview | str contains 'Live')
            let detail = ^$nu.current-exe --no-config-file $script info pi
            assert ($detail | str contains 'Live panes')
            assert ($detail | str contains 'Recent sessions')
            assert ($detail | str contains 'Fixture session')
            assert ($detail | str contains 'session-1')

            let no_live = ^$nu.current-exe --no-config-file $script info codex --json | from json --strict
            assert equal $no_live.live.agents []
            assert equal $no_live.history.state unsupported

            let unknown = ^$nu.current-exe --no-config-file $script info unknown | complete
            assert ($unknown.exit_code != 0)
            assert ($unknown.stderr | str contains 'Unknown agent unknown')

            let launched = ^$nu.current-exe --no-config-file $script pi --model 'fixture model' | from json --strict
            assert equal $launched.args [--model 'fixture model']
            assert equal $launched.cwd $worktree

            let harness_help = ^$nu.current-exe --no-config-file $script pi --help | from json --strict
            assert equal $harness_help.args [--help]

            let threads = ^$nu.current-exe --no-config-file $script threads --all --print | from json --strict
            assert equal $threads.args [--all --print]
            assert equal $threads.cwd $worktree

            let board = ^$nu.current-exe -n $script board --all --context none --json | from json
            assert equal $board.args [--all --context none --json --]

            let center = ^$nu.current-exe --no-config-file $script center | from json --strict
            assert equal $center.args [--center]
            assert equal (^$nu.current-exe -n $script | from json).args [--center]
            assert equal (^$nu.current-exe -n $script devbox | from json).args [devbox attach]
            assert equal (^$nu.current-exe -n $script devbox resume demo codex abc | from json).args [devbox resume demo codex abc]
            assert equal $center.cwd $worktree
            let remote_center = ^$nu.current-exe --no-config-file $script center --host arrakis | from json --strict
            assert equal $remote_center.args [--center --host arrakis]

            let session = 'session/local/pi/a%2Fb'
            let sessions = ^$nu.current-exe -n $script sessions --repo 'directory with spaces' --host local --json | from json
            assert equal $sessions.args [session sessions --host local --repo 'directory with spaces' --json]
            let review = ^$nu.current-exe -n $script review $session --json | from json
            assert equal $review.args [session review --json -- $session]
            for action in [attach resume] {
                let routed = ^$nu.current-exe -n $script $action $session | from json
                assert equal $routed.args [session $action -- $session]
            }
            let transfer = ^$nu.current-exe -n $script handoff $session --to local --harness goose --apply --expect abc --json | from json
            assert equal $transfer.args [session handoff --to local --harness goose --expect abc --apply --json -- $session]
            let receipts = ^$nu.current-exe -n $script handoffs --json | from json
            assert equal $receipts.args [session handoffs --json]
            let fresh = ^$nu.current-exe -n $script new pi --repo 'other tree' | from json
            assert equal $fresh.args [session new --repo 'other tree' -- pi]
            let hosted = ^$nu.current-exe -n $script cloud pi --prompt 'check the fixtures' --environment dev --preview | from json
            assert equal $hosted.args [exec --cloud --json --env dev -- 'check the fixtures']
            let recorded = ^$nu.current-exe -n $script cloud pi --prompt 'check the fixtures' --environment dev | from json
            assert equal $recorded.args [session cloud-receipt submit pi dev exec --cloud --json --env dev -- 'check the fixtures']

            let hosted_resume = ^$nu.current-exe -n $script cloud pi --session session-42 --preview | from json
            assert equal $hosted_resume.args [resume --cloud session-42]
            let hosted_reply = ^$nu.current-exe -n $script cloud pi --session session-42 --prompt 'Check again' --preview | from json
            assert equal $hosted_reply.args [exec resume --cloud -- session-42 'Check again']
            let invalid_id = ^$nu.current-exe -n $script cloud pi --session 'start a new task' --preview | complete
            assert ($invalid_id.exit_code != 0)
            let pairing = ^$nu.current-exe -n $script control pi pair --preview | from json
            assert equal $pairing.args [remote-control pair]
            assert equal $pairing.scope host
            assert $pairing.requires_allow_host_control
            let unconfirmed = ^$nu.current-exe -n $script control pi pair | complete
            assert ($unconfirmed.exit_code != 0)
            assert ($unconfirmed.stderr | str contains '--allow-host-control')
            let confirmed = ^$nu.current-exe -n $script control pi pair --allow-host-control | from json
            assert equal $confirmed.args [remote-control pair]
            with-env {FIXTURE_PROTECTED_CHECKOUT: yes} {
                let blocked = ^$nu.current-exe -n $script control pi pair --allow-host-control | complete
                assert ($blocked.exit_code != 0)
                assert ($blocked.stderr | str contains 'fixture protected checkout')
                let stopped = ^$nu.current-exe -n $script control pi stop | from json
                assert equal $stopped.args [remote-control stop]
            }
            for description in [session-42 'https://claude.ai/code/session_42'] {
                let ambiguous = ^$nu.current-exe -n $script cloud pi --environment dev --prompt $description --preview | complete
                assert ($ambiguous.exit_code != 0)
                assert ($ambiguous.stderr | str contains 'existing session')
            }

            let inventory = ^$nu.current-exe -n $script native-index --harness pi | from json
            assert equal $inventory.errors []
            assert equal $inventory.sessions.0.title untitled

            let exact = ^$nu.current-exe -n $script native-index --harness pi --id session-1 | from json
            assert equal ($exact.sessions | get id) [session-1]
            assert equal $exact.sessions.0.cwd $worktree

            let pane = ^$nu.current-exe -n $script attention --read $local_address --harness pi --session-id fixture-thread --checkout /selected
            assert equal ($pane | str trim) 'synthetic terminal capture'
            let wrong_host = ^$nu.current-exe -n $script attention --focus $local_address --harness pi --session-id fixture-thread arrakis | complete
            assert ($wrong_host.exit_code != 0)
            let wrong_checkout = ^$nu.current-exe -n $script attention --focus $local_address --harness pi --session-id fixture-thread --checkout /other | complete
            assert ($wrong_checkout.exit_code != 0)
            with-env {FIXTURE_PANE_SWITCH: ($root | path join switched)} {
                let stale_read = ^$nu.current-exe -n $script attention --read $local_address --harness pi --session-id fixture-thread --checkout /selected | complete
                assert ($stale_read.exit_code != 0)
                assert equal $stale_read.stdout ''
            }

            let attention = ^$nu.current-exe --no-config-file $script attention --json arrakis offline | from json --strict
            assert equal ($attention.agents | get host) [arrakis local]
            assert equal ($attention.agents | get pane_id) [7 7]
            assert equal ($attention.agents | get address) [$remote_address $local_address]
            let stale = ^$nu.current-exe -n $script attention --focus $remote_address --harness codex --session-id previous-thread arrakis | complete
            assert ($stale.exit_code != 0)
            assert ($stale.stderr | str contains 'another conversation')
            ^$nu.current-exe --no-config-file $script attention --focus $remote_address --harness codex --session-id fixture-thread arrakis
            let routed = open --raw $log | lines | each {|line| $line | from json --strict }
            assert equal ($routed.0 | last 2) [
                arrakis
                $"sh -c 'export WEZTERM_UNIX_SOCKET=\"$HOME/.local/state/wezterm/mux.sock\"; ty pane publish --tty ($remote_address) && ty pane focus ($remote_address)'"
            ]
            assert equal $routed.1 [pane present arrakis $remote_address 'remote workspace']
            assert equal ($attention.hosts | where host == offline | get 0.state) unavailable

            let unavailable = ^$nu.current-exe --no-config-file $script missing | complete
            assert ($unavailable.exit_code != 0)
            assert ($unavailable.stderr | str contains 'unavailable on PATH')
        }
    } catch {|failure|
        rm --recursive --force $root

        error make $failure
    }

    rm --recursive --force $root
}
