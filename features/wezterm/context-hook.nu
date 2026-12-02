def main [] {
    let pane = $env.WEZTERM_PANE? | default ''
    if $pane !~ '^[0-9]+$' { return }

    let result = ^timeout 2s ty pane address $pane | complete
    if $result.exit_code != 0 { return }

    let address = try {
        $result.stdout | from json --strict | get address
    }
    if $address == null { return }

    ^timeout 0.5s ty pane publish --tty $address | complete | ignore

    {
        hookSpecificOutput: {
            hookEventName: 'SessionStart'
            additionalContext: $"Your WezTerm pane is ($address). Use the ty skill to act beside this pane. Run ty shortcuts to discover plan and diff review commands."
        }
    } | to json --raw
}
