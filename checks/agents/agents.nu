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
    if $args == [--version] {
        if ($env.CURRENT_FILE | path basename) == "fixture-codex" {
            print --stderr "version probe failed"
            exit 2
        }
        print "fixture-pi 1.2.3"
        return
    }
    if $args == [--standalone session list --format json --max-count "5"] {
        return ([{id: session-1, title: "Fixture session", updated: 1764601200000}] | to json --raw)
    }
    {args: $args, cwd: $env.PWD} | to json --raw
}'

        for command in [fixture-pi fixture-codex threads task-board ere] {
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
        {discovery_state: fresh, agents: [($pane | select pane_id | merge {agent: $agent, status: $status, tty: $pane.tty_name, workspace: $workspace})]}
        | to json --raw | print
    }
    if ($args | is-empty) {
        do $report $local_pane pi done project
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
            agents: [
                {
                    name: pi
                    label: Pi
                    command: fixture-pi
                    sessionProvider: opencode-cli
                    launch: {
                        resumeArgs: [--resume]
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

            let center = ^$nu.current-exe --no-config-file $script center | from json --strict
            assert equal $center.args [--center]
            assert equal (^$nu.current-exe -n $script | from json).args [--center]
            assert equal (^$nu.current-exe -n $script devbox | from json).args [devbox attach]
            assert equal (^$nu.current-exe -n $script devbox resume demo codex abc | from json).args [devbox resume demo codex abc]
            assert equal $center.cwd $worktree
            let remote_center = ^$nu.current-exe --no-config-file $script center --host arrakis | from json --strict
            assert equal $remote_center.args [--center --host arrakis]

            let attention = ^$nu.current-exe --no-config-file $script attention --json arrakis offline | from json --strict
            assert equal ($attention.agents | get host) [arrakis local]
            assert equal ($attention.agents | get pane_id) [7 7]
            assert equal ($attention.agents | get address) [$remote_address $local_address]
            ^$nu.current-exe --no-config-file $script attention --focus $remote_address arrakis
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
