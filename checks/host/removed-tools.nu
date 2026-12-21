# Fails when a tracked file names a tool this repository removed, so a
# reference cannot return unnoticed. Only this file and the lock file, which
# records upstream history, may name them.
const banned = '(?i)wezterm|wezspawn|sysinit\.ty\b|\bty (pane|shortcuts?|open)\b|\btether\b|terminal-wezterm|llama\.cpp|llama-server|SYSINIT_NAV|IS_NVIM|agent-sessions\.(sh|jq)|attention\.nu'

const allowed = [
    'checks/host/removed-tools.nu'
    'flake.lock'
]

def main [source: path] {
    let hits = (
        glob --no-dir ($source | path join '**' '*')
        | each {|file|
            let name = $file | path relative-to $source
            if $name in $allowed { return [] }
            let text = try { open --raw $file | decode utf-8 } catch { return [] }
            $text
            | lines
            | enumerate
            | where {|line| $line.item =~ $banned }
            | each {|line| $'($name):($line.index + 1): ($line.item | str trim | str substring 0..120)' }
        }
        | flatten
    )
    if ($hits | is-not-empty) {
        print --stderr ($hits | str join "\n")
        error make {msg: $'($hits | length) references to removed tools'}
    }
}
