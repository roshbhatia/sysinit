use strands-index.nu
use transcript-index.nu

const codex_sessions = path self codex-sessions.mjs
export def inspect-harness [harness: record] {
    let executable = which $harness.command | where type == external | get -o 0.path
    let runtime = if $executable == null {
        {
            state: unavailable
            executable: null
            version: null
            exit_code: null
        }
    } else {
        let result = '' | ^timeout --kill-after=1s 5s $executable --version | complete
        let version = $result.stdout | lines | each {|line| $line | str trim } | where {|line| $line != '' } | get 0?
        let state = match $result.exit_code {
            0 if $version != null => 'reported'
            124 | 137 => 'timed_out'
            _ => 'failed'
        }
        {
            state: $state
            executable: $executable
            version: (if $state == reported { $version } else { null })
            exit_code: $result.exit_code
        }
    }
    $harness | insert runtime $runtime
}

export def inspect-sessions [harness: record, --all-checkouts, --id: string] {
    let provider = $harness.sessionProvider?
    let executable = $harness.runtime.executable
    if $provider == null or $executable == null {
        return {
            state: (if $provider == null { 'unsupported' } else { 'unavailable' })
            sessions: []
        }
    }

    let limit = if $all_checkouts { 40 } else { 5 }
    if $provider in [claude-jsonl pi-jsonl] {
        return {
            state: reported
            sessions: (transcript-index $provider $limit $all_checkouts --id $id)
        }
    }

    if $provider == strands-snapshots {
        return {
            state: reported
            sessions: (strands-index $limit $all_checkouts --id $id)
        }
    }

    let opencode_server = if $provider == opencode-cli and $all_checkouts {
        let status = '' | ^timeout 1s $executable service status | complete
        if $status.exit_code == 0 and ($status.stdout | str trim | str starts-with 'http') { [] } else { [--standalone] }
    }
    let command = match $provider {
        'codex-app-server' => [
            node
            $codex_sessions
            $executable
            ...(if $all_checkouts { [--all-checkouts] } else { [] })
            ...(if $id != null { [$id] } else { [] })
        ]
        'opencode-cli' if $id != null => [
            $executable
            ...$opencode_server
            api
            session.get
            --param
            $'sessionID=($id)'
        ]
        'opencode-cli' if $all_checkouts => [
            $executable
            ...$opencode_server
            api
            session.list
            --param
            $'limit=($limit)'
            --param
            archived=false
        ]
        'opencode-cli' => [
            $executable
            --standalone
            session
            list
            --format
            json
            --max-count
            $limit
        ]
        'goose-cli' if $id != null => [
            $executable
            session
            export
            $'--session-id=($id)'
            --format
            json
        ]
        'goose-cli' => [
            $executable
            session
            list
            --format
            json
            ...(if $all_checkouts { [] } else { [--working_dir $env.PWD] })
            --limit
            $limit
        ]
        'copilot-cli' => [
            $executable
            sessions
            list
            --local
            --json
            --limit
            $limit
            ...(if $all_checkouts { [] } else { [--cwd $env.PWD] })
        ]
        _ => {
            return {
                state: unsupported
                sessions: []
            }
        }
    }
    let deadline = if $all_checkouts { '15s' } else { '8s' }
    let result = '' | ^timeout --kill-after=1s $deadline ...$command | complete
    if $result.exit_code != 0 {
        return {
            state: (if $result.exit_code in [124 137] { 'timed_out' } else { 'failed' })
            sessions: []
        }
    }

    try {
        let payload = $result.stdout | from json --strict
        let records = match $provider {
            'opencode-cli' if $id != null => [$payload.data]
            'opencode-cli' if $all_checkouts => $payload.data
            'goose-cli' if $id != null => [$payload]
            _ => $payload
        }
        let data = match $provider {
            'codex-app-server' => $payload
            'opencode-cli' if $all_checkouts => {
                sessions: ($records | each {|session|
                    {
                        id: $session.id
                        title: ($session.title? | default $session.id)
                        cwd: $session.location.directory
                        updated: (($session.time.updated * 1_000_000 | into datetime) | format date "%+")
                    }
                })
            }
            'opencode-cli' => {
                sessions: ($payload | each {|session|
                    {
                        id: $session.id
                        title: ($session.title? | default $session.id)
                        cwd: ($session.directory? | default $env.PWD)
                        updated: (($session.updated * 1_000_000 | into datetime) | format date "%+")
                    }
                })
            }
            'goose-cli' => {
                sessions: ($records | each {|session|
                    {
                        id: $session.id
                        title: $session.name
                        cwd: $session.working_dir?
                        updated: $session.updated_at
                        provider: $session.provider_name?
                        model: $session.model_config?.model_name?
                    }
                })
            }
            'copilot-cli' => {
                sessions: ($payload.sessions | each {|session|
                    {
                        id: $session.resumeId
                        title: $session.name?
                        cwd: $session.cwd?
                        branch: $session.branch?
                        updated: $session.modifiedAt?
                    }
                })
            }
        }
        $data | insert state reported
    } catch {
        {
            state: failed
            sessions: []
        }
    }
}
