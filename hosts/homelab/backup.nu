const DATASET = "storage/services"
const SNAPSHOT = "homelab-backup"

def drop-snapshot [] {
    if (^zfs list -t snapshot $"($DATASET)@($SNAPSHOT)" | complete).exit_code == 0 {
        ^zfs destroy $"($DATASET)@($SNAPSHOT)"
    }
}

# Backs up from a snapshot so databases are captured at one instant.
def main [excludes: path] {
    let cluster = $env.RUNTIME_DIRECTORY | path join k0s
    mkdir $cluster
    ^k0s backup --save-path $cluster

    drop-snapshot
    ^zfs snapshot $"($DATASET)@($SNAPSHOT)"

    let result = try {
        if (^restic --insecure-no-password cat config | complete).exit_code == 10 { ^restic --insecure-no-password init }
        (^restic --insecure-no-password backup --exclude-file $excludes
            $"/($DATASET)/.zfs/snapshot/($SNAPSHOT)"
            $cluster
            /etc/k0s/secret-encryption.yaml
            /etc/homelab
            /opt/local-path-provisioner
            /var/lib/tailscaled-k9s)
        ^restic --insecure-no-password forget --group-by host --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
        ^restic --insecure-no-password check
        null
    } catch {|error|
        $error.msg
    }

    drop-snapshot
    if $result != null { error make {msg: $result} }
    touch ($env.STATE_DIRECTORY | path join last-success)
}
