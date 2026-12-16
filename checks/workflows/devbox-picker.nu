use std/assert

def main [script: path] {
    let dir = mktemp -d
    let ere = $dir | path join ere
    let nsc = $dir | path join nsc
    [
        '#!/bin/sh'
        'echo "$*" >> "$CALLS"'
        'case "$2" in'
        `recent) echo '[{"box":"demo","session":"codex-abc","agent":"codex","thread":"abc"},{"box":"demo","session":"codex-abc"}]' ;;`
        `list) echo '[{"id":"vm1","name":"demo"}]' ;;`
        '*) exit 2 ;;'
        'esac'
    ] | str join (char nl) | save $ere
    "#!/bin/sh\nprintf '%s\\n' \"$INSTANCES\"\n" | save $nsc
    chmod +x $ere $nsc
    let request = {|op, id|
        {
            kind: request
            version: provider/v1
            requestId: fixture
            capability: $op
            input: {id: $id}
        }
        | to json --raw
        | ^$nu.current-exe -n --stdin $script $ere
        | from json
    }
    with-env {PATH: ($env.PATH | prepend $dir), CALLS: ($dir | path join calls), INSTANCES: 'null'} {
        let listed = do $request picker.list ''
        assert equal $listed.status ok
        let attachments = $listed.output.items | where {|r| $r.search | str starts-with Attach }
        let attach = $attachments | first
        assert ($attach.search | str ends-with stopped)
        assert equal (do $request picker.open $attach.id).status error
        assert equal (do $request picker.open stale).status error
        with-env {INSTANCES: '[{"labels":{"devbox.id":"vm1"}}]'} {
            let item = (do $request picker.open $attach.id).output
            assert equal $item.command [$ere devbox attach --agent codex -- demo abc]
            let terminal = (do $request picker.open ($attachments | last).id).output
            assert equal $terminal.command [$ere devbox attach -- demo codex-abc]
            assert ($terminal.label != $item.label)
        }
        assert (open --raw $env.CALLS | lines | all {|line| $line in ['devbox list' 'devbox recent'] })
    }
}
