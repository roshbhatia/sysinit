# The shortcut owns pane discovery and placement. The CLI returns portable artifacts.
def --wrapped main [
    --pane: string
    --cwd: path
    --fullscreen
    ...arguments: string
] {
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
    let bundle = do {
        cd $directory
        ^pr-review ...$args --artifacts
    } | from json
    let layout = if $fullscreen {
        [--direction float]
    } else {
        [--direction down --percent 60]
    }
    ^ty pane spawn $context.address --cwd $bundle.directory ...$layout -- $env.SYSINIT_PR_REVIEW_PANE show $bundle.spec $bundle.breakdown ...([$bundle.image] | compact)
}

def 'main show' [spec: path, breakdown: path, image?: path] {
    if $image != null {
        let size = term size
        ^wezterm imgcat --width $size.columns --height ([
            1
            ($size.rows - 3)
        ] | math max) $image
        print 'Enter  Open breakdown    t  Walkthrough and diffs    q  Close'
        loop {
            let event = input listen --types [key]
            match $event.code {
                enter => { ^$env.SYSINIT_PR_REVIEW_OPEN $breakdown }
                t => { break }
                q | esc => { return }
            }
        }
    }
    ^terminal-ui review $spec $breakdown
}
