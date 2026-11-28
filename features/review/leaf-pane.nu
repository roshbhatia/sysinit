use ./placement.nu review-placement

const usage = "Usage: leaf-pane plan [--pane ID] [--cwd PATH] [--fullscreen] [--wait DURATION] -- plan.md
       leaf-pane review|branch [--pane ID] [--cwd PATH] [--fullscreen] [--wait DURATION] -- [diff options]

Open Leaf beside a WezTerm pane and return the local verdict path as JSON.
"

def --wrapped main [
    view?: string
    --pane: string
    --cwd: path = '.'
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

    if $view not-in [plan review branch] {
        error make {msg: "Expected 'plan', 'review', or 'branch'"}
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

    let workspace = $cwd | path expand --strict
    let target = $pane | default ($env.WEZTERM_PANE? | default '')
    if $target == '' { error make {msg: "Provide --pane or run from a WezTerm pane"} }

    let context = ^ty pane context $target | from json --strict
    let placement = review-placement $context.pane $fullscreen
    let layout = if $placement.zoom {
        [--direction float]
    } else {
        [--direction $placement.direction --percent $placement.percent]
    }

    let directory = ^mktemp -d | str trim
    let result = $directory | path join verdict.json
    let leaf = which leaf | first | get path
    let leaf_view = if $view == branch { 'review' } else { $view }
    let leaf_args = if $view == branch {
        $leaf_args | prepend '--branch'
    } else {
        $leaf_args
    }
    let command = ["--" $leaf $leaf_view --result $result] ++ $leaf_args
    let opened = (
        ^ty pane spawn $context.address --cwd $workspace ...$layout ...$command
        | from json --strict
    )

    let response = {pane_id: $opened.pane_id, source_pane: $context.address, result: $result}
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
