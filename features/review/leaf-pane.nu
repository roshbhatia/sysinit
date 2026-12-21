const usage = "Usage: leaf-pane open|pr [--pane ID] [--cwd PATH] [--fullscreen] -- [file, URL, or PR]
       leaf-pane plan [--pane ID] [--cwd PATH] [--fullscreen] [--wait DURATION] -- plan.md
       leaf-pane review|branch [--pane ID] [--cwd PATH] [--fullscreen] [--wait DURATION] -- [diff options]

Open Leaf in a new Rex tab. Review views also return the local verdict path.
"

def --wrapped main [
    view?: string
    --pane: string
    --cwd: path
    --fullscreen
    --wait: duration
    ...args: string
] {
    if $view == null or $view in [--help -h help] or $args in [
        [--help]
        [-h]
    ] {
        print --no-newline $usage
        return
    }

    if $view not-in [open pr plan review branch] {
        error make {msg: "Expected 'open', 'pr', 'plan', 'review', or 'branch'"}
    }

    if $wait != null and $wait <= 0sec { error make {msg: "The wait duration must be positive"} }

    let leaf_args = if $args.0? == '--' {
        $args | skip 1
    } else {
        $args
    }
    if ($leaf_args | any {|arg| $arg in [--result --print --wait --reply-to --help -h] }) {
        error make {msg: "Pass only the plan path or diff source and options. leaf-pane manages delivery."}
    }

    let target = $pane | default ($env.REX_BLOCK? | default '')
    if $target == '' { error make {msg: "Provide --pane or run from a Rex pane"} }

    let workspace = if $cwd != null {
        $cwd | path expand --strict
    } else {
        $env.PWD
    }

    let review = $view in [plan review branch]
    if not $review and $wait != null { error make {msg: '--wait requires a plan or review'} }
    let result = if $review {
        ^mktemp -d | str trim | path join verdict.json
    }
    let leaf = which leaf | first | get path
    let leaf_view = if $view == branch { 'review' } else { $view }
    let command = [$leaf $leaf_view] ++ (if $review { [--result $result] } else { [] }) ++ (if $view == branch { [--branch] } else { [] }) ++ $leaf_args
    # A block ID names its session, which a command outside a pane lacks.
    let opened = ^rex run --session $target --cwd $workspace --label leaf --json -- ...$command | from json --strict

    let response = {pane_id: $opened.block_ids.0, source_pane: $target}
    let response = if $review {
        $response | insert result $result
    } else {
        $response
    }
    if $wait == null { return ($response | to json --raw) }

    let deadline = (date now) + $wait
    while not ($result | path exists) {
        let remaining = $deadline - (date now)
        if $remaining <= 0sec {
            error make {msg: $"Review is still open or closed before saving. Result path: ($result)"}
        }
        sleep ([
            $remaining
            250ms
        ] | math min)
    }

    $response | insert review (open --raw $result | from json --strict) | to json --raw
}
