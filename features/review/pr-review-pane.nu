# Closing the floating review returns to the underlying terminal.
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
    let id = ^ty pane spawn $context.address --direction float --cwd $directory -- $executable --tui ...$args | from json --strict | get pane_id
    {pane_id: $id, source_pane: $context.address} | to json --raw
}
