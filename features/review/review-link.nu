use ../git/review-checkpoint.nu snapshot
use ./hook-event.nu [normalize finished-plan]
use ./turn-history.nu [retain-turn prune-turns remember-last-turn]
use ./timing.nu review-timing

def link-directory [] {
    $env.XDG_STATE_HOME? | default ($env.HOME | path join .local state) | path join agent-diff links
}

def review-target [directory: path] {
    let git = ^git -C $directory rev-parse --path-format=absolute --show-toplevel --git-common-dir --git-dir | complete

    if $git.exit_code != 0 {
        return {
            directory: $directory
            labels: [
                ($directory | path basename)
            ]
        }
    }

    let paths = $git.stdout | lines
    let root = $paths.0 | path expand --strict
    let repository = $paths.1 | path dirname | path basename

    let checkout = if $paths.1 != $paths.2 {
        $root | path basename
    } else {
        let branch = ^git -C $root symbolic-ref --quiet --short HEAD | complete

        if $branch.exit_code == 0 {
            $branch.stdout | str trim
        } else {
            ^git -C $root rev-parse --short HEAD | str trim
        }
    }

    {
        directory: $root
        labels: [$repository $checkout]
    }
}

def review-link [cwd: path] {
    let directory = $cwd | path expand --strict

    if ($directory | path type) != dir { return }

    let target = review-target $directory
    let id = $target.directory | hash sha256 | str substring 0..<16
    let links = link-directory
    let path = $links | path join $id

    if not ($path | path exists) {
        mkdir $links

        ^chmod 700 $links

        ^ln -sT -- $target.directory $path | complete | ignore
    }

    if ($path | path expand --strict) == $target.directory {
        let labels = $target.labels | each {|name|
            $name | url encode --all
            | str replace --all '%2D' '-'
            | str replace --all '%2E' '.'
            | str replace --all '%5F' '_'
            | str replace --all '%7E' '~'
        } | str join '/'

        $"review://changes/($labels)/($id)"
    }
}

def resolve-link [uri: string] {
    let parts = $uri | parse --regex '^review://(?:(?:changes/(?:[A-Za-z0-9._~%-]+/){1,2})|worktree/)?(?<id>[0-9a-f]{16})(?:\?turn=(?<turn>[0-9a-f]{16}))?$'

    if ($parts | is-empty) {
        error make {msg: 'Invalid review link'}
    }

    let directory = try {
        link-directory | path join $parts.0.id | path expand --strict
    } catch {
        error make {msg: 'The review checkout is unavailable'}
    }

    if ($directory | path type) != dir {
        error make {msg: 'The review checkout is unavailable'}
    }

    {
        directory: $directory
        turn: ($parts.0.turn | default --empty null)
    }
}

def dispatch-review [encoded: string] {
    let request = $encoded | decode hex | decode utf-8 | from json --strict
    let address = $request.address
    if $address !~ '^pane:[0-9a-f]{64}:\d+$' {
        error make {msg: 'Expected a mux-scoped review pane address'}
    }

    $env.WEZTERM_UNIX_SOCKET = $env.HOME | path join .local state wezterm mux.sock
    let placement = if $request.fullscreen? == true { [--fullscreen] } else { [] }
    if $request.uri? != null {
        let target = resolve-link $request.uri
        let turn = if $target.turn == null { [] } else { [--turn $target.turn] }
        exec ty shortcut nvim review --pane-id $address --cwd $target.directory ...$placement ...$turn
    }

    let pane_flag = $request.paneFlag
    if $pane_flag not-in [--pane --pane-id] {
        error make {msg: 'Expected a review shortcut pane option'}
    }
    let directory = $request.cwd | path expand --strict
    let file = if $request.path? != null {
        cd $directory
        [
            '--'
            ($request.path | path expand --strict)
        ]
    } else {
        []
    }

    exec ty shortcut $request.provider $request.name $pane_flag $address --cwd $directory ...$placement ...$file
}

def turn-link [baseline: record, tree: string] {
    cd $baseline.directory

    if $tree == $baseline.tree { return }

    let link = review-link $baseline.directory
    let turn = retain-turn (link-directory) $baseline.directory $baseline.tree $tree
    let changed = ^git diff --name-only -z $baseline.tree $tree -- | complete

    let files = if $changed.exit_code == 0 {
        $changed.stdout | split row (char nul) | where {|path| $path != ''} | length
    }

    {
        uri: $"($link)?turn=($turn)"
        turn: $turn
        files: $files
    }
}

def open-review [link: record, origin: string, refresh_only: bool] {
    let target = resolve-link $link.uri
    let args = [
        agent-diff
        --pane-id
        $origin
        --cwd
        $target.directory
        --background
    ]
    let args = $args ++ (if $target.turn == null { [] } else { [--turn $target.turn] })
    let args = $args ++ (if $refresh_only { [--if-open] } else { [] })

    ^sh -c '"$@" </dev/null >/dev/null 2>&1 &' review ...$args
}

def review-notice [
    link: record
    title: string
    origin?: string
    --refresh-only
    --plan-notice: string
] {
    if $origin != null and $plan_notice == null {
        try {
            open-review $link $origin $refresh_only
        } catch {|failure|
            print -e $"agent-review-link: ($failure.msg)"
        }
    }
    notice $link $title --plan-notice $plan_notice
}

def open-plan [plan: string, origin: string, cwd: path] {
    let directory = ^mktemp -d | str trim
    let path = $directory | path join plan.md
    $plan | save $path
    try {
        let opened = ^timeout 5s leaf-pane plan --pane $origin --cwd $cwd -- $path | from json --strict
        $"Plan opened in Leaf. Leaf review result: ($opened.result)"
    } catch {|failure|
        rm $path
        ^rmdir $directory | complete | ignore
        print -e $"agent-review-link: ($failure.msg)"
    }
}

def notice [link: record, title: string, --plan-notice: string] {
    let files = $link.files?

    let scope = match $files {
        null => $title
        1 => $"($title) · 1 file"
        _ => $"($title) · ($files) files"
    }

    let label = if ($env.WEZTERM_PANE? | default '') =~ '^\d+$' {
        $"($scope) · ⌘-click below"
    } else {
        $scope
    }

    let rule = '----------------------------------------'

    let lines = [$rule $label $link.uri $rule]
    {
        systemMessage: ($lines | prepend (if $plan_notice == null { [] } else { [$plan_notice] }) | str join "\n")
    } | to json --raw
}

def main [
    target: string = '.'
    --hook
    --harness: string = 'legacy'
    --auto-open
    --dispatch # Run a GUI review request inside the host's native mux.
    --resolve
    --json
    --prune
] {
    if $dispatch {
        dispatch-review $target
        return
    }

    if $resolve {
        let resolved = resolve-link $target

        return (
            if $json {
                $resolved | to json --raw
            } else {
                $resolved.directory
            }
        )
    }

    if $prune {
        let checkout = ^git -C $target rev-parse --show-toplevel | str trim

        prune-turns (link-directory) ($checkout | path expand --strict) --force

        return
    }

    if not $hook { return (review-link $target) }

    let input = $in

    try {
        let payload = $input | from json --strict
        let event = normalize $payload $harness
        let pane = $env.WEZTERM_PANE? | default ''
        let in_wezterm = $auto_open and $pane =~ '^\d+$'
        let plan = if $in_wezterm {
            try { finished-plan $payload $harness } catch {|failure| print -e $"agent-review-link: ($failure.msg)" }
        }
        let origin = if $in_wezterm and ($plan != null or $event.phase? in [edit stop]) {
            try {
                let address = ^timeout 1s ty pane address $pane | from json --strict | get address
                ^timeout 1s ty pane publish --tty $address | complete | ignore
                $address
            }
        }
        let plan_notice = if $origin != null and $plan != null and ($plan | str trim | is-not-empty) {
            open-plan $plan $origin ($payload.cwd? | default $env.PWD)
        }

        if $event == null {
            if $plan_notice != null { return ({systemMessage: $plan_notice} | to json --raw) }
            return
        }

        let session = $event.session
        let pending = link-directory | path join turns
        let marker = $pending | path join ($session | hash sha256)
        let baseline_path = $'($marker).baseline.json'

        match $event.phase {
            'start' => {
                rm --force $marker $baseline_path

                let cwd = $event.cwd
                let root = ^git -C $cwd rev-parse --show-toplevel | complete

                if $root.exit_code == 0 {
                    let directory = $root.stdout | str replace --regex '\n$' '' | path expand --strict

                    cd $directory

                    let started = date now
                    let tree = snapshot

                    review-timing 'prompt-snapshot' $started

                    mkdir $pending

                    ^chmod 700 (link-directory)

                    {directory: $directory, tree: $tree} | to json --raw | save $baseline_path
                }

                return
            }
            'stop' => {
                let link = if ($baseline_path | path exists) {
                    let baseline = open $baseline_path

                    cd $baseline.directory

                    let started = date now
                    let tree = snapshot

                    review-timing 'turn-snapshot' $started

                    let link = turn-link $baseline $tree

                    if $link != null {
                        remember-last-turn (link-directory) $baseline.directory $link.turn
                    }

                    rm --force $baseline_path $marker

                    try {
                        prune-turns (link-directory) $baseline.directory
                    } catch {|failure|
                        print -e $"agent-review-link: ($failure.msg)"
                    }

                    $link
                } else if ($marker | path exists) {
                    let link = open --raw $marker

                    rm $marker

                    {uri: $link}
                }

                if $link == null {
                    if $plan_notice != null { return ({systemMessage: $plan_notice} | to json --raw) }
                    return
                }

                return (review-notice $link 'Review turn edits' $origin --plan-notice $plan_notice)
            }
            'edit' => { }
        }

        if ($baseline_path | path exists) {
            let baseline = open $baseline_path
            let previous = if ($marker | path exists) { open --raw $marker } else { $baseline.tree }

            cd $baseline.directory

            let started = date now
            let tree = snapshot

            review-timing 'edit-snapshot' $started

            let link = turn-link ($baseline | update tree $previous) $tree

            if $link != null {
                $tree | save --force $marker

                return (review-notice $link 'Review edit' $origin --refresh-only)
            }
        } else if not ($marker | path exists) {
            let link = review-link ($event.cwd)

            if $link != null {
                mkdir $pending

                $link | save --force $marker

                return (review-notice {uri: $link} 'Review edit' $origin --refresh-only)
            }
        }
    } catch {|failure|
        print -e $"agent-review-link: ($failure.msg)"
    }
}
