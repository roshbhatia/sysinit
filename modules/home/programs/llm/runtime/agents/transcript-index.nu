# Only the top-level, per-project transcripts represent selectable Claude or Pi sessions.
export def main [
    provider: string
    limit: int
    all_checkouts: bool
    --id: string
] {
    let pi = $provider == pi-jsonl
    let root = if $pi {
        let agent_dir = $env.PI_CODING_AGENT_DIR? | default ($env.HOME | path join .pi agent)
        let settings = try { open ($agent_dir | path join settings.json) }
        $env.PI_CODING_AGENT_SESSION_DIR? | default $settings.sessionDir? | default ($agent_dir | path join sessions)
    } else {
        $env.CLAUDE_CONFIG_DIR? | default ($env.HOME | path join .claude) | path join projects
    }
    if not ($root | path exists) { return [] }

    let directory = $env.PWD
    cd $root
    let wanted = $id
    let project_files = glob --no-dir '*/*.jsonl'
    # Pi's --session-dir can select a flat store instead of its default per-checkout tree.
    let files = if $pi {
        $project_files | append (glob --no-dir '*.jsonl')
    } else {
        $project_files
    }
    let candidates = $files | where {|path|
        $wanted == null or $pi or ($path | path parse | get stem) == $wanted
    } | each {|path| try { ls $path | first } } | where type == file | sort-by --reverse modified
    $candidates | each {|f|
        # A leading attachment can be large. Skip a partial JSON record at the byte boundary.
        let records = ^head -c 131072 -- $f.name | lines | each {|line| try { $line | from json --strict } }
        let id = if $pi {
            $records | where type == session | get -o 0.id
        } else {
            $f.name | path parse | get stem
        }
        let pattern = if $pi { '^[a-zA-Z0-9]([a-zA-Z0-9._-]*[a-zA-Z0-9])?$' } else { '^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$' }
        if $id == null or ($id !~ $pattern) or ($wanted != null and $id != $wanted) { return null }
        let session = $records | where {|r|
            if $pi { $r.type? == session and $r.id? == $id } else { $r.sessionId? == $id and $r.isSidechain? != true }
        } | where {|r| ($r.cwd? | default '' | str starts-with '/') } | get 0?
        if $session == null or (not $all_checkouts and $session.cwd != $directory) { return null }
        let tail = ^tail -c 32768 -- $f.name | lines | each {|line| try { $line | from json --strict } }
        let title = if $pi {
            $tail | where type == session_info | get -o name | default [] | reverse | get -o 0
        } else {
            let entries = $tail | where {|r| $r.sessionId? == $id }
            $entries | where type == custom-title | get -o customTitle | default [] | reverse | get -o 0 | default (
                $entries | where type == ai-title | get -o aiTitle | default [] | reverse | get -o 0
            )
        }
        {
            id: $id
            title: ($title | default ($session.cwd | path basename))
            cwd: $session.cwd
            branch: $session.gitBranch?
            updated: ($f.modified | format date '%+')
            path: ($f.name | path expand)
        }
    } | first $limit
}
