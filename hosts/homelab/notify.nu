# ntfy servers do not share messages, so the first one that accepts the alert delivers it.
def main [title: string, message: string, --priority: string = "default"] {
    for server in ($env.HOMELAB_NTFY_SERVERS | split row ' ') {
        try {
            http post --max-time 10sec --headers [Title $title Priority $priority] $"($server)/homelab" $message | ignore
            return
        } catch {
            print --stderr $"($server) did not accept the alert"
        }
    }
    error make {msg: "no ntfy server accepted the alert"}
}
