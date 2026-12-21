# Run a command in a new Rex tab from outside a Rex pane, then bring Rex forward.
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

    ^$rex run ...$target ...$args
    ^/usr/bin/open -b com.superlogical.rex
}
