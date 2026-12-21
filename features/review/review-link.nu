use ../git/review-checkpoint.nu snapshot
use ./hook-event.nu [normalize finished-plan]
use ./turn-history.nu [retain-turn prune-turns remember-last-turn]
use ./timing.nu review-timing

def link-directory [] {
    $env.XDG_STATE_HOME? | default ($env.HOME | path join .local state) | path join agent-diff links
}

def git-root [directory: path] {
    let git = ^git -C $directory rev-parse --show-toplevel | complete
    if $git.exit_code == 0 {
        $git.stdout | str replace --regex '\n$' '' | path expand --strict
    }
}

def snapshot-at [directory: path, operation: string] {
    cd $directory
    let started = date now
    let tree = snapshot
    review-timing $operation $started
    $tree
}

def patch-roots [payload: record, cwd: path] {
    if $payload.tool_target_is_remote? == true { return [] }
    let command = $payload.tool_input?.command? | default ''
    let patched = $command
    | lines
    | parse --regex '^\*\*\* (?:Add File: |Update File: |Delete File: |Move to: )(?<file>.+)$'
    | get file
    [$payload.tool_input?.file_path? $payload.tool_input?.notebook_path?]
    | compact
    | append $patched
    | each {|file|
        let target = if ($file | path split | first) == '/' { $file } else { $cwd | path join $file }
        mut directory = $target | path expand | path dirname
        while not ($directory | path exists) {
            $directory = $directory | path dirname
        }
        git-root $directory
    }
    | compact
    | uniq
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

# Rex names a default block only while one session exists. With more, the app
# records the session it last focused; that record is the only place the
# focused session of a link click is written down.
def focused-block [] {
    let direct = ^rex block inspect --json | complete
    if $direct.exit_code == 0 {
        return ($direct.stdout | from json --strict | get block.block_id)
    }
    let preferences = $env.HOME | path join Library Preferences com.superlogical.rex.plist
    let session = (
        ^/usr/bin/plutil -extract 'Workspace\.lastFocusedSession' raw -o - $preferences
        | decode base64
        | decode utf-8
        | from json --strict
        | get sessionID
    )
    ^rex block inspect --session $session --json | from json --strict | get block.block_id
}

# A clicked link arrives without a pane, so the review belongs to the focused one.
def dispatch-review [uri: string] {
    let target = resolve-link $uri
    let turn = if $target.turn == null { [] } else { [--turn $target.turn] }
    let pane = focused-block
    let opened = ^agent-diff --pane-id $pane --cwd $target.directory --review --json ...$turn | from json --strict

    # The app keeps showing its current tab when the CLI makes another or
    # focuses a pane in one, so it is told to show the review's.
    if (which rex-app | is-not-empty) {
        let block = ^rex block inspect $opened.pane_id --json | from json --strict
        ^rex-app session.select $"session_id=($block.session_id)" $"window_id=($block.block.window_id)" | complete | ignore
    }
}

# Rex makes a `file://` URL clickable, and no other form of a review link. The
# link is therefore also written to a `.review` file, which the opener app
# from modules/darwin/home/default-apps.nix owns, and the notice shows that
# file's URL. A click opens the file; the app reads the link and dispatches it.
def link-file [uri: string] {
    if $nu.os-info.name != macos or ($env.REX_BLOCK? | is-empty) { return }

    let directory = link-directory | path dirname | path join open
    let name = $uri | parse --regex '(?<id>[0-9a-f]{16})\?turn=(?<turn>[0-9a-f]{16})$' | get 0
    let path = $directory | path join $'($name.id)-($name.turn).review'

    mkdir $directory
    ls $directory | where modified < ((date now) - 30day) | each {|stale| rm --force $stale.name } | ignore
    $uri | save --force $path

    $'file://($path)'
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

    let uri = $"($link)?turn=($turn)"

    {
        uri: $uri
        file: (link-file $uri)
        turn: $turn
        files: $files
    }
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

def notice-lines [links: list<record>, title: string] {
    $links | each {|link|
        let files = $link.files?

        let scope = match $files {
            null => $title
            1 => $"($title) · 1 file"
            _ => $"($title) · ($files) files"
        }

        let label = if $link.file? != null {
            $"($scope) · ⌘-click below"
        } else {
            $scope
        }
        [$label ($link.file? | default $link.uri)]
    }
}

# Copilot shows a hook's progress lines and reads no `systemMessage`.
def notice [
    links: list<record>
    title: string
    --plan-notice: string
    --harness: string = 'legacy'
] {
    let rule = '----------------------------------------'
    let blocks = notice-lines $links $title
    if $blocks == [] and $plan_notice == null {
        return
    }
    if $harness == copilot {
        return (
            $blocks
            | flatten
            | each {|line| {type: progress, message: $line} | to json --raw }
            | str join "\n"
        )
    }
    let lines = $blocks | each {|block| [$rule ...$block $rule] } | flatten

    {
        systemMessage: ($lines | prepend (if $plan_notice == null { [] } else { [$plan_notice] }) | str join "\n")
    } | to json --raw
}

def main [
    target: string = '.'
    --hook
    --harness: string = 'legacy'
    --event-name: string # Names the hook event when the payload does not.
    --auto-open # Open finished plans in Leaf.
    --dispatch # Open a clicked review link beside the focused Rex pane.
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
        let payload = $input | from json --strict | if $event_name == null { $in } else { upsert hook_event_name $event_name }
        let event = normalize $payload $harness
        let pane = $env.REX_BLOCK? | default ''
        let plan = if $auto_open and $pane != '' {
            try { finished-plan $payload $harness } catch {|failure| print -e $"agent-review-link: ($failure.msg)" }
        }
        let origin = if $plan != null and ($plan | str trim | is-not-empty) { $pane }
        let plan_notice = if $origin != null {
            open-plan $plan $origin ($payload.cwd? | default $env.PWD)
        }

        if $event == null {
            if $plan_notice != null { return ({systemMessage: $plan_notice} | to json --raw) }
            return (if $harness == gemini { '{}' })
        }

        let pending = link-directory | path join turns
        let marker = $pending | path join ($event.session | hash sha256)
        let baseline_path = $'($marker).baseline.json'
        # Antigravity shows nothing from a Stop hook, so the notice waits here
        # for the next prompt, whose hook can show markdown to the user.
        let deferred_path = $'($marker).notice'

        # A prompt sent while a turn runs also starts here. The turn's baseline
        # stays, so that its Stop still compares against the state before the
        # first edit. Stop removes the file.
        let baselines = if ($baseline_path | path exists) {
            let saved = open $baseline_path
            if ($saved | describe) =~ '^record' {
                let previous = if ($marker | path exists) { open --raw $marker } else { $saved.tree }
                [
                    ($saved | insert previous $previous)
                ]
            } else {
                $saved
            }
        } else {
            []
        }

        let roots = match $event.phase {
            'start' => {
                [
                    (git-root $event.cwd)
                ] | compact
            }
            'before-edit' => { patch-roots $payload $event.cwd }
            _ => { [] }
        }

        if $event.phase in [start before-edit] {
            let added = $roots | where {|directory| $directory not-in $baselines.directory? } | each {|directory|
                let tree = snapshot-at $directory 'prompt-snapshot'
                {directory: $directory, tree: $tree, previous: $tree}
            }
            if ($added | is-not-empty) {
                mkdir $pending
                ^chmod 700 (link-directory)
                $baselines ++ $added | to json --raw | save --force $baseline_path
            }
            if $harness != gemini { return }
            if not ($deferred_path | path exists) { return '{}' }
            let deferred = open --raw $deferred_path
            rm --force $deferred_path
            return (
                {
                    injectSteps: [
                        {systemMessage: {systemMessage: '', metadata: {user_markdown: $deferred}}}
                    ]
                } | to json --raw
            )
        }

        if $event.phase == 'stop' {
            let links = $baselines | each {|baseline|
                let tree = snapshot-at $baseline.directory 'turn-snapshot'
                let link = turn-link $baseline $tree
                if $link != null {
                    remember-last-turn (link-directory) $baseline.directory $link.turn
                }
                try {
                    prune-turns (link-directory) $baseline.directory
                } catch {|failure|
                    print -e $"agent-review-link: ($failure.msg)"
                }
                $link
            } | compact
            rm --force $baseline_path $marker
            if $harness == gemini {
                let deferred = notice-lines $links 'Review previous turn edits' | flatten
                if ($deferred | is-not-empty) {
                    $deferred | str join "\n\n" | save --force $deferred_path
                }
                return '{}'
            }
            return (notice $links 'Review turn edits' --plan-notice $plan_notice --harness $harness)
        }

        let edited_roots = if $harness == codex { patch-roots $payload $event.cwd } else { [] }
        mut links = []
        mut updated = []
        for baseline in $baselines {
            if ($edited_roots | is-not-empty) and $baseline.directory not-in $edited_roots {
                $updated = $updated | append $baseline
                continue
            }
            let tree = snapshot-at $baseline.directory 'edit-snapshot'
            let link = turn-link ($baseline | update tree $baseline.previous) $tree
            if $link != null {
                $links = $links | append $link
            }
            $updated = $updated | append ($baseline | update previous $tree)
        }
        if ($links | is-not-empty) {
            $updated | to json --raw | save --force $baseline_path
            return (notice $links 'Review edit')
        }
    } catch {|failure|
        print -e $"agent-review-link: ($failure.msg)"
    }
}
