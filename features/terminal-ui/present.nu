def --wrapped main [
    --pane: string
    --cwd: path
    --fullscreen
    --wait: duration
    --breakdown: path
    ...paths: string
] {
    let files = if $paths.0? == '--' {
        $paths | skip 1
    } else {
        $paths
    }
    if ($files | length) != 1 { error make {msg: 'Provide exactly one terminal UI spec file'} }
    if $wait != null and $wait <= 0sec { error make {msg: 'The wait duration must be positive'} }

    let spec = $files.0 | path expand --strict
    ^terminal-ui check $spec

    let target = $pane | default ($env.WEZTERM_PANE? | default '')
    if $target == '' { error make {msg: 'Provide --pane or run from a WezTerm pane'} }
    let context = ^ty pane context $target | from json --strict
    let workspace = if $cwd != null {
        $cwd | path expand --strict
    } else if $pane != null {
        $context.pane.cwd | url parse | get path | url decode | path expand --strict
    } else {
        $env.PWD
    }
    let layout = if $fullscreen {
        [--direction float]
    } else {
        [--direction down --percent 55]
    }
    let result = ^mktemp -d | str trim | path join result.json
    let renderer = which terminal-ui | where type == external | first | get path
    let view = if $breakdown == null {
        [view $spec $result]
    } else {
        [
            review
            $spec
            ($breakdown | path expand --strict)
            $result
        ]
    }
    let environment = if $breakdown != null and $env.SYSINIT_PR_REVIEW_CLI? != null {
        [env $"SYSINIT_PR_REVIEW_CLI=($env.SYSINIT_PR_REVIEW_CLI)"]
    } else {
        []
    }
    let opened = ^ty pane spawn $context.address --cwd $workspace ...$layout -- ...$environment $renderer ...$view | from json --strict
    let response = {pane_id: $opened.pane_id, source_pane: $context.address, result: $result}

    if $wait == null { return ($response | to json --raw) }

    let deadline = (date now) + $wait
    while not ($result | path exists) {
        let remaining = $deadline - (date now)
        if $remaining <= 0sec {
            error make {msg: $"No result was returned. Result path: ($result)"}
        }
        sleep ([
            $remaining
            250ms
        ] | math min)
    }

    $response | insert outcome (open --raw $result | from json --strict) | to json --raw
}
