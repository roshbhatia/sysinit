use std/assert

def main [script: path] {
    let script = $script | path expand --strict
    let root = mktemp --directory | path expand --strict
    let config = $root | path join cfg
    let claude = $root | path join claude projects checkout
    let pi = $root | path join pi checkout
    mkdir ($config | path join sysinit) ($config | path join nushell) $claude $pi
    touch ($config | path join nushell config.nu) ($config | path join nushell env.nu)
    let id = 'abcdef00-0000-4000-9000-000000000001'
    let repo = $root | path join 'repo one'
    let snapshots = $repo | path join .agent sessions strand-1 scopes agent primary snapshots
    mkdir $snapshots
    let file = $claude | path join $'($id).jsonl'

    try {
        {
            data: {
                messages: []
            }
        } | to json | save ($snapshots | path join snapshot_latest.json)
        {
            sessionId: $id
            cwd: $repo
            type: user
            message: {content: 'private turn text'}
        } | to json --raw | save $file
        (char newline) + ({type: custom-title, sessionId: $id, customTitle: 'Checked the build'} | to json --raw) | save --append $file
        # A transcript with a copied or mismatched identity does not represent its filename.
        {sessionId: $id, cwd: $root} | to json --raw | save ($claude | path join 'abcdef00-0000-4000-9000-000000000002.jsonl')
        {type: session, id: 'custom.pi-1', cwd: $repo} | to json --raw | save ($pi | path join 'fixture.jsonl')
        {
            agents: [
                {name: claude, command: nu, sessionProvider: claude-jsonl}
                {name: pi, command: nu, sessionProvider: pi-jsonl}
                {name: strands, command: nu, sessionProvider: strands-snapshots}
                {
                    name: unavailable
                    command: sysinit-fixture-missing
                    sessionProvider: codex-app-server
                }
            ]
        } | to json | save ($config | path join sysinit agents.json)
        with-env {XDG_CONFIG_HOME:$config, CLAUDE_CONFIG_DIR: ($root | path join claude), PI_CODING_AGENT_SESSION_DIR: ($root | path join pi)} {
            cd $repo
            let output = ^$nu.current-exe --no-config-file $script native-index
            assert not ($output | str contains 'private turn text')
            let index = $output | from json --strict
            assert equal $index.errors []
            assert equal ($index.sessions | get id | sort) ([$id 'custom.pi-1' strand-1] | sort)
            assert equal ($index.sessions | where harness == claude | first | get path) $file
            assert equal ($index.sessions | where harness == claude | first | get title) 'Checked the build'
            let exact = ^$nu.current-exe -n $script native-index --harness pi --id custom.pi-1 | from json --strict
            assert equal ($exact.sessions | get id) ['custom.pi-1']
            let absent = ^$nu.current-exe -n $script native-index --harness pi --id other | from json --strict
            assert equal $absent.sessions []
        }
    } catch {|err|
        rm --recursive --force $root
        error make $err
    }
    rm --recursive --force $root
}
