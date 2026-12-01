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

export def inspect-sessions [harness: record] {
    let provider = $harness.sessionProvider?
    let executable = $harness.runtime.executable
    if $provider == null or $executable == null {
        return {
            state: (if $provider == null { 'unsupported' } else { 'unavailable' })
            sessions: []
        }
    }

    let command = match $provider {
        'codex-app-server' => [
            node
            ($env.FILE_PWD | path join codex-sessions.mjs)
            $executable
        ]
        'opencode-cli' => [
            $executable
            --standalone
            session
            list
            --format
            json
            --max-count
            5
        ]
        'goose-cli' => [
            $executable
            session
            list
            --format
            json
            --working_dir
            $env.PWD
            --limit
            5
        ]
    }
    let result = '' | ^timeout --kill-after=1s 8s ...$command | complete
    if $result.exit_code != 0 {
        return {
            state: (if $result.exit_code in [124 137] { 'timed_out' } else { 'failed' })
            sessions: []
        }
    }

    try {
        let payload = $result.stdout | from json --strict
        let data = match $provider {
            'codex-app-server' => $payload
            'opencode-cli' => {
                sessions: ($payload | each {|session|
                    {
                        id: $session.id
                        title: $session.title
                        updated: (($session.updated * 1_000_000 | into datetime) | format date "%+")
                    }
                })
            }
            'goose-cli' => {
                sessions: ($payload | each {|session|
                    {
                        id: $session.id
                        title: $session.name
                        updated: $session.updated_at
                        provider: $session.provider_name?
                        model: $session.model_config?.model_name?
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
