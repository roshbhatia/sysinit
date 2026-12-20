# Perform a client action in the Rex app on this machine.
#
# `rex do` refuses to choose when a second app, such as a phone, is connected
# to the same server, so the local app is named by its transport.
def main [
    --rex: path # Rex CLI
    ...args: string # Action name and its key=value arguments
]: nothing -> nothing {
    let clients = (^$rex --autostart=false client ls --json | from json | get clients)
    let local = (
        $clients
        | where {|client| ($client.info?.kind? == "app") and ($client.principal?.transport? == "unix") }
    )
    if ($local | is-empty) {
        exit 1
    }
    ^$rex --autostart=false -C ($local | first | get client_id) do ...$args
}
