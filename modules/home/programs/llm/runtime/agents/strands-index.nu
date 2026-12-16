# Strands can register several stores for one checkout. The CLI's default resume
# opens .agent/sessions in that checkout, so only advertise snapshots it can open.
export def main [limit: int, all_checkouts: bool, --id: string] {
    let cwd = $env.PWD
    let path = $env.HOME | path join .strands cli session-roots.json
    let catalog = if ($path | path exists) { open $path }
    let roots = if $all_checkouts and $catalog.version? == 1 { $catalog.roots } else { [] }
    $roots
    | append {workspace: $cwd, directory: ($cwd | path join .agent sessions)}
    | where {|r| $r.directory == ($r.workspace | path join .agent sessions) and ($r.directory | path exists) }
    | uniq-by directory
    | each {|r|
        cd $r.directory
        let snapshots = try { ls */scopes/agent/*/snapshots/snapshot_latest.json | where type == file } catch { [] }
        $snapshots | sort-by --reverse modified | each {|f|
            let name = $f.name | path split | first
            if ($id != null and $id != $name) or ($name !~ '^[A-Za-z0-9][A-Za-z0-9._-]*$') { return null }
            let metadata = try { open ($name | path join cli-session.json) }
            {
                id: $name
                title: ($metadata.name? | default $name)
                cwd: $r.workspace
                updated: ($f.modified | format date '%+')
                path: ($f.name | path expand)
            }
        } | uniq-by id
    }
    | flatten
    | sort-by --reverse updated
    | first $limit
}
