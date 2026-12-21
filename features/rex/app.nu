# Perform a client action in the Rex app on this machine.
#
# `rex do` refuses to choose when a second app, such as a phone, is connected
# to the same server, so the local app is named by its transport. The
# arguments are those of `rex do`: an action, then key=value pairs or --args.
def --wrapped main [...args: string]: nothing -> nothing {
    let rex = $env.REX_APP_CLI
    let clients = (^$rex --autostart=false client ls --json | from json | get clients)
    let local = (
        $clients
        | where {|client|
            # A restarted app leaves its old client listed as lost for a while.
            ($client.info?.kind? == "app") and ($client.principal?.transport? == "unix") and ($client.connection_state? == "connected")
        }
    )
    if ($local | is-empty) {
        print --stderr 'rex-app: the Rex app on this machine is not connected to its server'
        exit 1
    }
    ^$rex --autostart=false -C ($local | first | get client_id) do ...$args
}
