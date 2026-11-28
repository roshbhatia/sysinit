def main [] {
    let pane = $env.WEZTERM_PANE? | default ''
    if $pane !~ '^[0-9]+$' { return }

    let result = ^timeout 2s ty pane address $pane | complete
    if $result.exit_code != 0 { return }

    let address = try {
        $result.stdout | from json --strict | get address
    }
    if $address == null { return }

    {
        hookSpecificOutput: {
            hookEventName: 'SessionStart'
            additionalContext: $"Your WezTerm pane is ($address). Use the ty skill to act beside this pane, and leaf-pane for requested plan and diff reviews."
        }
    } | to json --raw
}
