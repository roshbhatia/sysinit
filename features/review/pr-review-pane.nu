# Closing the review tab returns to the originating terminal.
def --wrapped main [--pane: string, --cwd: path, ...arguments: string] {
    let target = $pane | default $env.REX_BLOCK?
    if $target == null { error make {msg: 'Select a Rex pane with --pane'} }
    let directory = $cwd | default $env.PWD
    let args = if $arguments.0? == '--' {
        $arguments | skip 1
    } else {
        $arguments
    }
    let executable = which pr-review | first | get path
    # A block ID names its session, which a command outside a pane lacks.
    let id = ^rex run --session $target --cwd $directory --label review --json -- $executable --tui ...$args | from json --strict | get block_ids.0
    {pane_id: $id, source_pane: $target} | to json --raw
}
