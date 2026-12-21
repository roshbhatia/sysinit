# Run a command in a new Rex tab from outside a Rex pane, then show that tab.
#
# Rex names a default session only while one exists. With more, the app records
# the session it last focused, and a session that is gone falls back to the
# first. The arguments are those of `rex run`; they are untyped because Nushell
# reads a bare `true` or number as its own type.
def --wrapped main [...args]: nothing -> nothing {
    let rex = $env.REX_RUN_CLI
    let sessions = ^$rex api call session.list | from json | get sessions.session_id
    let preferences = $env.HOME | path join Library Preferences com.superlogical.rex.plist
    let recorded = ^/usr/bin/plutil -extract 'Workspace\.lastFocusedSession' raw -o - $preferences | complete

    let focused = if $recorded.exit_code == 0 {
        $recorded.stdout | str trim | decode base64 | decode utf-8 | from json | get sessionID
    }

    let session = if $focused in $sessions {
        $focused
    } else {
        $sessions | get 0?
    }
    let target = if $session == null { [] } else { [--session $session] }

    # The app keeps showing its current tab when the CLI makes another, so it
    # is told to show the new one.
    let made = ^$rex run ...$target --json ...$args | from json
    let block = ^$rex block inspect ($made.block_ids | first) --json | from json
    ^$env.REX_RUN_APP session.select $"session_id=($block.session_id)" $"window_id=($block.block.window_id)" | complete | ignore
    ^/usr/bin/open -b com.superlogical.rex
}
