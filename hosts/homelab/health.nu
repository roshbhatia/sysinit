def problem [key: string, message: string] { {key: $key, message: $message} }

def disk-usage [] {
    [/ /storage/services] | where {|mount| (^findmnt --mountpoint $mount | complete).exit_code == 0 } | each {|mount|
        let used = ^df --output=pcent $mount | lines | last | str replace '%' '' | str trim | into int
        if $used >= 90 { problem $"disk:($mount)" $"($mount) is ($used)% full" }
    }
}

def failed-units [] {
    ^systemctl list-units --state=failed --no-legend --plain | lines | each {|line|
        let unit = $line | split row ' ' | first
        problem $"unit:($unit)" $"($unit) failed"
    }
}

def smart [] {
    ^lsblk --json --nodeps --output NAME,TYPE | from json | get blockdevices | where type == disk and name !~ '^zram' | each {|disk|
        let report = ^smartctl --json --health $"/dev/($disk.name)" | complete | get stdout | from json
        if ($report.smart_status?.passed? == false) { problem $"smart:($disk.name)" $"($disk.name) failed its SMART health check" }
    }
}

def pools [] {
    if (which zpool | is-empty) { return [] }
    ^zpool list -H -o name,health | lines | split column "\t" name health | where health != ONLINE | each {|pool|
        problem $"pool:($pool.name)" $"Storage pool ($pool.name) is ($pool.health | str lowercase): check its disks"
    }
}

def peer [] {
    let name = $env.HOMELAB_PEER
    if (^ping -c 3 -W 3 $name | complete).exit_code != 0 {
        [
            (problem $"peer:($name)" $"($name) does not answer")
        ]
    } else {
        []
    }
}

def cluster [] {
    if (which k0s | is-empty) { return [] }
    let result = ^k0s kubectl get nodes -o json | complete
    if $result.exit_code != 0 {
        return [
            (problem cluster "The Kubernetes API does not answer")
        ]
    }
    $result.stdout | from json | get items | where {|node|
        ($node.status.conditions | where type == Ready | first | get status) != "True"
    } | each {|node| problem $"node:($node.metadata.name)" $"Kubernetes node ($node.metadata.name) is not ready" }
}

# The homepage shows these problems to the household.
def publish [problems: list<any>] {
    if (which k0s | is-empty) { return }
    let manifest = {
        apiVersion: v1
        kind: ConfigMap
        metadata: {name: host-health, namespace: homepage}
        data: {
            checkedAt: (date now | format date "%s")
            problems: ($problems | to json --raw)
        }
    }
    let result = $manifest | to json | ^k0s kubectl apply -f - | complete
    if $result.exit_code != 0 { print --stderr $"Could not publish to the homepage: ($result.stderr)" }
}

# Alerts on changes only, so a known problem does not repeat every run.
def main [] {
    let state = $env.STATE_DIRECTORY | path join problems.json
    let host = sys host | get hostname
    let before = if ($state | path exists) { open $state } else { [] }
    let now = [
        (disk-usage)
        (failed-units)
        (smart)
        (pools)
        (peer)
        (cluster)
    ] | flatten | compact

    let new = $now | where key not-in ($before | get --optional key)
    let resolved = $before | where key not-in ($now | get --optional key)

    if ($new | is-not-empty) {
        ^homelab-notify --priority high $"($host): problem" ($new | get message | str join "\n")
    }
    if ($resolved | is-not-empty) {
        ^homelab-notify $"($host): resolved" ($resolved | get message | str join "\n")
    }
    $now | to json | save --force $state
    publish $now
}
