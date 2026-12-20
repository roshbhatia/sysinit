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

        with-env {
            XDG_CONFIG_HOME: $config
            PATH: ($env.PATH | prepend $bin)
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

            let pi = ^$nu.current-exe --no-config-file $script info fixture-pi --json | from json --strict
            assert equal ($pi.harnesses | get name) [pi]
            assert equal $pi.harnesses.0.runtime.executable ($bin | path join fixture-pi)
            assert equal $pi.harnesses.0.runtime.version 'fixture-pi 1.2.3'
            assert equal $pi.harnesses.0.launch.resumeArgs [--resume]
            assert equal $pi.history.state reported
            assert equal $pi.history.sessions.0.id session-1

            let overview = ^$nu.current-exe --no-config-file $script info
            assert ($overview | str contains 'Harness')
            let detail = ^$nu.current-exe --no-config-file $script info pi
            assert ($detail | str contains 'Recent sessions')
            assert ($detail | str contains 'Fixture session')
            assert ($detail | str contains 'session-1')

            let no_live = ^$nu.current-exe --no-config-file $script info codex --json | from json --strict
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
