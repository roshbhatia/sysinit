def main --wrapped [tool: string, ...arguments: string] {
    let input = $in

    let root = $env.REVIEW_FIXTURE

    match $tool {
        gh => {
            ($arguments | to json --raw) + "\n" | save --append ($root | path join gh-calls)

            if $arguments.0 == auth {
                print fixture-token
            } else if $arguments.0 == api {
                let revisions = open ($root | path join revisions.json)

                if ($arguments.1 | str contains /compare/) {
                    {
                        merge_base_commit: {sha: $revisions.base}
                    } | to json --raw | print
                } else {
                    {
                        base: {sha: $revisions.base}
                        head: {sha: $revisions.head}
                    } | to json --raw | print
                }
            }
        }
        ask => {
            "call\n" | save --append ($root | path join ask-calls)

            print $env.ASK_RESPONSE

            exit ($env.ASK_EXIT? | default '0' | into int)
        }
        provider => {
            {
                envelope: ($input | from json --strict)
                arguments: $arguments
            } | to json --raw | print

            exit ($env.PROVIDER_EXIT? | default '0' | into int)
        }
        changes => {
            {
                files: (^git diff --cached --name-only)
                head: (^git rev-parse HEAD | str trim)
            } | to json | save --force observed.json
        }
        hunk => {
            {
                arguments: $arguments
                authenticated: ($env.GH_TOKEN? == fixture-token)
                explicit: $env.GITHUB_TOKEN?
            } | to json | save --force hunk.json

            exit ($env.HUNK_EXIT? | default '0' | into int)
        }
        nvim => {
            if '--headless' in $arguments {
                let expression = $arguments | last

                if $env.RPC_FAIL? == '1' { exit 1 }

                match $expression {
                    'getcwd()' => { print $env.DIFF_ROOT }
                    $expression if ($expression | str contains 'get_current_view()') => {
                        print (if ($root | path join diffview-inactive | path exists) { 0 } else { 1 })
                    }
                    $expression if ($expression | str contains '.select(') => {
                        if ($expression | str contains '"refresh":true') {
                            touch ($root | path join review-refreshed)
                        }

                        print 1
                    }
                    $expression if ($expression | str contains '.jump(_A.position, _A.review)') => {
                        $expression | save --force ($root | path join source-jump.txt)

                        print 1
                    }
                    "execute('checktime | DiffviewRefresh')" => {
                        touch ($root | path join refreshed)
                    }
                    'getpid()' => { print 123 }
                    _ => { exit 1 }
                }
            } else {
                $arguments | to json | save --force editor.json
            }
        }
        rex => {
            match ($arguments | first 2) {
                [block, ls] => {
                    {
                        blocks: (open ($root | path join panes.json))
                    } | to json --raw | print
                }
                [api, call] => {
                    {
                        sessions: [
                            {session_id: 'session:1'}
                        ]
                    } | to json --raw | print
                }
                [block, focus] => {
                    $arguments | to json | save --force ($root | path join activation.json)
                }
                _ => {
                    $arguments | to json | save --force ($root | path join split.json)

                    let index = (
                        $arguments
                        | enumerate
                        | where item == --listen
                        | first
                        | get index
                    ) + 1

                    touch ($arguments | get $index)

                    open ($root | path join panes.json) | append {block_id: 'block:8'} | to json | save --force ($root | path join panes.json)

                    {
                        anchor_id: 'block:7'
                        block_ids: ['block:8']
                    } | to json --raw | print
                }
            }
        }
        lock => {
            touch ($root | path join lock-ready)

            while not ($root | path join lock-release | path exists) { sleep 10ms }
        }
    }
}
