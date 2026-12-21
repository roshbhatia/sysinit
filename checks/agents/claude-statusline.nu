use std/assert

# Runs Claude Code's status line command the way Claude Code does: one JSON
# payload on stdin, one rendered line on stdout.
def render [command: string, context: record] {
    let directory = mktemp --directory
    let payload = {
        cwd: $directory
        session_id: statusline-check
        model: {id: claude-opus-5-5, display_name: Opus}
        workspace: {current_dir: $directory, project_dir: $directory}
        context_window: ({context_window_size: 200000} | merge $context)
    }
    let result = with-env {HOME: $directory} {
        $payload | to json | ^bash -c $command | complete
    }
    rm --recursive --force $directory
    assert equal $result.exit_code 0 $result.stderr
    $result.stdout | ansi strip
}

def main [command: string] {
    assert equal (render $command {used_percentage: 8, remaining_percentage: 92}) 'Opus 8% ctx'
    assert equal (render $command {used_percentage: 37.6, remaining_percentage: 62.4}) 'Opus 37% ctx'
    assert equal (render $command {used_percentage: null, remaining_percentage: null, current_usage: null}) 'Opus'
    assert equal (render $command {}) 'Opus'
}
