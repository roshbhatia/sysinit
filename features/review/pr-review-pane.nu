# The agent's terminal remains available while the review occupies its own tab.
def --wrapped main [--pane: string, --cwd: path, ...arguments: string] {
    let target = $pane | default $env.WEZTERM_PANE?
    if $target == null { error make {msg: 'Select a WezTerm pane with --pane'} }
    let context = ^ty pane context $target | from json
    let directory = $cwd | default (
        $context.pane.cwd
        | url parse
        | get path
        | url decode
    )
    let args = if $arguments.0? == '--' {
        $arguments | skip 1
    } else {
        $arguments
    }
    let executable = which pr-review | first | get path
    let id = ^wezterm cli spawn --pane-id $context.pane.pane_id --cwd $directory -- $executable --tui ...$args | str trim
    {pane_id: $id, source_pane: $context.address} | to json --raw
}
