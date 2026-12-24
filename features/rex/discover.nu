# Rex owns the directory. Only rows created from a stable tailnet node ID
# belong to this job. Hand-added rows take precedence over matching labels.
export def candidates [status: record, suffix: string, local_name: string] {
    if $status.BackendState != 'Running' or $status.MagicDNSSuffix != $suffix {
        error make {msg: 'Tailnet unavailable or different from the configured tailnet'}
    }
    let self = $status.Self.DNSName | split row '.' | first
    $status.Peer | values | each {|peer|
        let dns = $peer.DNSName | str lowercase | str trim --right --char '.'
        let parts = $dns | split row '.'
        let label = $parts.0 | str replace --regex '-rex$' ''
        if ($parts | skip 1 | str join '.') == $suffix and $parts.0 == $'($label)-rex' and $label =~ '^[a-z0-9][a-z0-9-]*$' and $label not-in [$local_name $self] and 'tag:work' not-in ($peer.Tags? | default []) {
            {added_from: $'sysinit-tailnet/($peer.ID)', label: $label, endpoints: [$'https://($dns)' $'ssh://($label)']}
        }
    }
}

export def reconcile [
    desired: list<any>
    stored: list<any>
    visible: list<any>
    previous_missing: list<any>
] {
    let managed = $stored | where {|h| ($h.added_from? | default '') | str starts-with 'sysinit-tailnet/' }
    let wanted = $desired | each {|h| $h.added_from }
    let missing = $managed | where {|h| $h.added_from not-in $wanted } | each {|h| $h.id }
    let put = ($desired | each {|row|
        let old = $managed | where added_from == $row.added_from | get -o 0
        let collision = $visible | any {|h| ($h.label | str lowercase) == $row.label and $h.id != $old.id? }
        if not $collision {
            if $old == null { $row } else if $old.label != $row.label or $old.endpoints != $row.endpoints {
                $old | merge $row
            }
        }
    })
    {
        put: $put
        remove: ($missing | where {|id| $id in $previous_missing })
        missing: $missing
    }
}

def main [suffix: string, local_name: string] {
    let desired = candidates (^tailscale status --json | from json) $suffix $local_name
    let directory = (^rex --autostart=false --timeout 3s hosts --json | from json)
    if not $directory.home.reached { return }
    let stored = (
        ^rex --autostart=false api call hosts.list
        | from json
        | get -o hosts
        | default []
    )
    let visible = $directory.hosts | default [] | each {|entry| $entry.host }
    let path = (
        ($env.XDG_STATE_HOME? | default ($nu.home-dir | path join '.local/state'))
        | path join 'sysinit/rex-missing.json'
    )
    let previous = if ($path | path exists) { open $path } else { [] }
    let plan = (reconcile $desired $stored $visible $previous)
    for host in $plan.put {
        {host: $host} | to json -r | ^rex --autostart=false api call hosts.put - | ignore
    }
    for id in $plan.remove {
        {id: $id} | to json -r | ^rex --autostart=false api call hosts.remove - | ignore
    }
    if $previous != $plan.missing {
        mkdir ($path | path dirname)
        $plan.missing | to json | save --force $path
    }
}
