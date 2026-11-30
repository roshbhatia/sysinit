def main [
    --ssh-keygen: path
    --sshd: path
    --config: path
    --host-key: path
] {
    if not ($host_key | path exists) {
        mkdir ($host_key | path dirname)
        ^$ssh_keygen -q -t ed25519 -N "" -C "arda" -f $host_key
    }
    exec $sshd -f $config
}
