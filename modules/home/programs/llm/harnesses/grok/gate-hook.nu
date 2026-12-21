def main [gate: path] {
    let hook = $in | from json
    let tool = match ($hook.toolName? | default '' | str lowercase) {
        'bash' | 'shell' | 'shell_command' | 'run_terminal_command' => 'Bash'
        'edit' | 'edit_file' | 'search_replace' => 'Edit'
        'write' | 'write_file' => 'Write'
        'read' | 'read_file' => 'Read'
        _ => ($hook.toolName? | default '')
    }

    let input = $hook.toolInput? | default {}
    # Grok names its events in snake case; the gate matches Claude's names.
    let event = $hook.hookEventName | split row '_' | each {|word| $word | str capitalize } | str join

    if $event == 'PreToolUse' and $tool == 'Bash' and (($input.command? | describe) != 'string') {
        error make {msg: 'Grok shell hook did not supply a command'}
    }

    let outcome = {
        version: 'gate.event/v1'
        harness: grok
        event: $event
        session: $hook.sessionId
        cwd: $hook.cwd
        tool: $tool
        input: $input
        prompt: ($hook.prompt? | default '')
        raw: $hook
    } | to json --raw | ^$gate hook --harness json --format exit-code | complete

    if $outcome.exit_code == 2 {
        let action = if $event == 'UserPromptSubmit' { 'block' } else { 'deny' }
        {
            decision: $action
            reason: ($outcome.stderr | str trim)
        } | to json --raw
    } else if $outcome.exit_code != 0 {
        error make {msg: $outcome.stderr}
    }
}
