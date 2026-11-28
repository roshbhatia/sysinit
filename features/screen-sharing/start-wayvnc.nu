def main [tailscale: path, wayvnc: path, config: path] {
    let address = ^$tailscale ip -4 | str trim

    if ($address | is-empty) {
        error make {msg: "Tailscale has no IPv4 address"}
    }

    exec $wayvnc --config $config $address
}
