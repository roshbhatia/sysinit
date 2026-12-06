use ../wezterm/mux.nu wezterm-socket
use ./turn-history.nu [read-turn last-turn]
use ./timing.nu review-timing
use ./placement.nu review-placement

const script = path self
const diffview_ready = 'luaeval("(function() local ok, lib = pcall(require, \x27diffview.lib\x27); local view = ok and lib.get_current_view(); return view and view.ready and 1 or 0 end)()")'

def run-command [arguments: list<string>] {
    let program = $arguments | first

    ^timeout 8s $program ...($arguments | skip 1) | complete
}

def command-output [arguments: list<string>] {
    let result = run-command $arguments

    if $result.exit_code != 0 {
        error make {
            msg: ($result.stderr | str trim | default 'WezTerm command failed')
        }
    }

    $result.stdout | str trim
}

def panes [] {
    command-output [ty panes] | from json --strict | get panes
}

def review-key [parts: list<string>] {
    $parts | str join '|' | hash sha256 | str substring 0..19
}

def saved-pane [state: path, key: string] {
    try {
        open --raw ($state | path join $'($key).json') | from json --strict
    } catch {
        {}
    }
}

def restore-focus [previous: record, owner: record, review_pane: string] {
    let selected = (
        panes
        | where {|item| $item.tab_id == $owner.tab_id and $item.is_active? == true }
        | get -o 0.pane_id
    )

    if $selected == null or $selected == $previous.pane_id { return }

    if $selected == $owner.pane_id or ($selected | into string) == $review_pane {
        command-output [
            ty
            pane
            focus
            ($previous.pane_id | into string)
        ] | ignore
    }
}

def rpc [socket: path, expression: string] {
    run-command [
        nvim
        --headless
        --clean
        --server
        $socket
        --remote-expr
        $expression
    ]
}

def select-review [socket: path, refresh: bool, range?: list<string>] {
    let lua = 'require("sysinit_workbench.review").select(_A.refresh, _A.range)'
    let range_fields = if $range != null { {range: $range} } else { {} }
    let args = (
        {refresh: $refresh}
        | merge $range_fields
        | to json --raw
        | str replace --all "'" "''"
    )

    rpc $socket ("luaeval('" + $lua + "', json_decode('" + $args + "'))")
}

def jump-to-source [socket: path, position: record, review: bool] {
    let lua = 'require("sysinit_workbench.source").jump(_A.position, _A.review) and 1 or 0'
    let args = {position: $position, review: $review} | to json --raw | str replace --all "'" "''"
    let expression = "luaeval('" + $lua + "', json_decode('" + $args + "'))"
    let result = rpc $socket $expression

    if $result.exit_code != 0 or ($result.stdout | str trim) != '1' {
        error make {msg: $"The review editor could not open ($position.file)."}
    }
}

def review-file [root: path, file: string] {
    let target = $root | path join $file | path expand --strict
    let relative = $target | path relative-to $root

    if ($relative | path split | get 0?) == '..' or ($target | path type) != file {
        error make {msg: $"Expected a file inside ($root): ($file)"}
    }

    $target
}

def resolve-target [options: record] {
    let git_root = if not $options.directory {
        run-command [git -C $options.cwd rev-parse --show-toplevel]
    }

    let directory_mode = $options.directory or (
        ($options.allow_directory or $options.file == null)
        and $options.base == null
        and not $options.turn_review
        and $git_root.exit_code? != 0
    )

    if $options.against != null and $options.file == null {
        error make {msg: '--against also requires --file.'}
    }

    let root = if $directory_mode {
        let resolved = $options.cwd | path expand --strict

        if ($resolved | path type) != dir { error make {msg: 'Expected a directory.'} }

        $resolved
    } else {
        if $git_root.exit_code != 0 { error make {msg: 'The current directory is not a Git worktree.'} }

        $git_root.stdout | str trim | path expand
    }

    let target = if $options.file != null { review-file $root $options.file } else { $root }

    let pathspec = if $options.file != null and not $directory_mode {
        $target | path relative-to $root | prepend ':(top,literal)' | str join
    }

    let unchanged_file = if $pathspec != null and $options.allow_directory and $options.base == null {
        let status = run-command [
            git
            -C
            $root
            status
            --porcelain
            --untracked-files=all
            --
            $pathspec
        ]

        $status.exit_code == 0 and ($status.stdout | is-empty)
    } else {
        false
    }

    let directory = $directory_mode or $unchanged_file

    let review = if ($options.review or $options.file == null or $options.allow_directory) and not $directory and $options.base == null and $options.note_session == null {
        $options.turn_review or (run-command [
            git
            -C
            $root
            rev-parse
            --verify
            HEAD
        ]).exit_code == 0
    } else {
        false
    }

    if $options.note_session != null and ((not $directory and $options.base == null) or $options.note_session !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') {
        error make {
            msg: 'Review notes require a workspace UUID and Git review also requires an explicit base.'
        }
    }

    if $directory and $options.base != null { error make {msg: '--base requires Git review.'} }

    if ($directory and $options.note_session != null) != ($options.note_command != null) {
        error make {msg: 'Directory notes require both --note-session and --note-command.'}
    }

    if $options.against != null and not $directory { error make {msg: '--against requires directory review.'} }

    let baseline = if $options.against != null { review-file ($options.against | path expand --strict) $options.file }

    let position = if $options.file != null {
        {
            file: $target
            line: (if ($options.line | default 0) > 0 { $options.line })
            column: ([$options.column 1] | compact | math max)
        }
    }

    {
        root: $root
        target: $target
        pathspec: $pathspec
        directory: $directory
        review: $review
        baseline: $baseline
        position: $position
    }
}

def editor-command [
    target: record
    socket: path
    state_home: path
    revision: string
    note_session
    note_command
    range: list<string>
    direction: string
] {
    let nvim = [nvim --cmd 'let g:sysinit_pr_review = v:true' --listen $socket]

    if $target.review {
        let args = if ($range | is-not-empty) {
            'vim.json.decode(' + ($range | to json --raw | to json --raw) + ')'
        } else {
            'nil'
        }

        [
            ...$nvim
            -c
            (
                'lua require("sysinit_workbench.review_terminal").open(' + $args + ', ' + ($direction | to json --raw) + ')'
            )
        ]
    } else if $target.directory {
        let browse = $target.baseline == null and $target.position == null

        let setup = if $browse or $note_session != null {
            let notes = if $note_session == null {
                {}
            } else {
                {note_command: $note_command, note_workspace: $note_session}
            }

            let options = {browse: $browse} | merge $notes | to json --raw | to json --raw

            [
                -c
                (
                    'lua require("sysinit_workbench.directory_review").setup(vim.json.decode(' + $options + '))'
                )
            ]
        } else {
            []
        }

        let comparison = if $browse {
            []
        } else if $target.baseline == null {
            [-- $target.target]
        } else {
            [-d -- $target.baseline $target.target]
        }

        let environment = if $note_session != null { [env $"XDG_STATE_HOME=($state_home)"] } else { [] }

        [...$environment ...$nvim ...$setup ...$comparison]
    } else {
        let head = run-command [
            git
            -C
            $target.root
            rev-parse
            --verify
            $revision
        ]

        let diff_args = (
            if $head.exit_code == 0 { [$revision] } else { [] }
        ) | append (if $target.pathspec != null { [-- $target.pathspec] } else { [] })

        let diff = if $target.pathspec == null {
            [
                -c
                ($diff_args | prepend DiffviewOpen | str join ' ')
            ]
        } else {
            [
                -c
                (
                    'lua require("diffview").open(vim.json.decode(' + ($diff_args | to json --raw | to json --raw) + '))'
                )
            ]
        }

        if $note_session == null {
            [...$nvim ...$diff]
        } else {
            let provider_directory = $env.CHANGES_PROVIDERS_DIRECTORY?

            let variables = [$"XDG_STATE_HOME=($state_home)"]
            | append (
                if $provider_directory != null { [$"CHANGES_PROVIDERS_DIRECTORY=($provider_directory)"] } else { [] }
            )

            let options = {provider: 'local-notes', from: $revision, session: $note_session} | to json --raw | to json --raw

            let configure = 'lua require("changes.notes").setup(vim.json.decode(' + $options + '))'

            [
                env
                ...$variables
                ...$nvim
                -c
                $configure
                ...$diff
            ]
        }
    }
}

def main [
    --cwd: path = '.'
    --pane-id: string # WezTerm pane ID or address.
    --base: string
    --turn: string
    --last-turn # Open the latest completed turn for this worktree.
    --directory
    --allow-directory
    --review
    --file: string
    --line: int
    --column: int
    --against: path
    --note-session: string
    --note-command: path
    --fullscreen # Use the fullscreen review size for a new split.
    --background
    --if-open
    --json
] {
    let target_pane = $pane_id | default ($env.WEZTERM_PANE? | default '')
    let parent = if ($target_pane | str starts-with 'pane:') {
        command-output [ty pane address $target_pane] | from json --strict | get pane_id
    } else {
        $target_pane
    }

    if $parent !~ '^\d+$' { error make {msg: 'No WezTerm pane. Run agent-diff from a WezTerm session.'} }

    if $last_turn and $turn != null {
        error make {msg: 'Use either --last-turn or --turn.'}
    }
    let turn_review = $last_turn or $turn != null
    if ($turn_review and ($directory or $base != null or $file != null or $note_session != null)) or ($turn != null and $turn !~ '^[0-9a-f]{16}$') {
        error make {msg: 'Expected a turn review for a Git worktree.'}
    }

    let request = resolve-target {
        cwd: $cwd
        directory: $directory
        allow_directory: $allow_directory
        base: $base
        turn_review: $turn_review
        review: $review
        file: $file
        line: $line
        column: $column
        against: $against
        note_session: $note_session
        note_command: $note_command
    }

    let root = $request.root
    let state = ($env.XDG_STATE_HOME? | default ($env.HOME | path join .local state)) | path join agent-diff
    let turn = if $last_turn { last-turn ($state | path join links) $root } else { $turn }
    let range = if $turn != null { read-turn $root $turn } else { [] }
    let target = $request.target
    let directory = $request.directory
    let review = $request.review
    let baseline = $request.baseline
    let position = $request.position
    let connection = wezterm-socket

    if $connection != '' {
        $env.WEZTERM_UNIX_SOCKET = $connection
    }

    let revision = if $base == null {
        'HEAD'
    } else {
        let resolved = run-command [
            git
            -C
            $root
            rev-parse
            --verify
            --end-of-options
            $'($base)^{commit}'
        ]

        if $resolved.exit_code != 0 { error make {msg: 'The diff base is not a commit.'} }

        $resolved.stdout | str trim
    }

    mkdir $state

    let parent = if $review {
        let live_panes = panes
        let selected = $live_panes | where {|pane| ($pane.pane_id | into string) == $parent } | first 1 | get 0?
        if $selected == null { error make {msg: 'The invoking pane is no longer live.'} }

        # A review opened from inside Reviewr keeps the original feedback destination.
        $live_panes | where tab_id == $selected.tab_id | each {|pane|
            let id = $pane.pane_id | into string
            let key = review-key [$root $id $connection reviewr]
            let saved = saved-pane $state $key
            if $saved.pane? == $selected.pane_id {
                $id
            }
        } | first 1 | get 0? | default $parent
    } else {
        $parent
    }
    let key_parts = [
        $root
        $parent
        $connection
    ]

    let key_parts = if $review {
        $key_parts | append reviewr
    } else if $directory {
        $key_parts | append [
            directory
            $target
            ($baseline | default '')
            ($note_session | default '')
        ]
    } else if $base == null {
        $key_parts | append (if $file != null { [$target] } else { [] })
    } else {
        $key_parts | append [
            $revision
            ($note_session | default '')
        ] | append (if $file != null { [$target] } else { [] })
    }

    let key = review-key $key_parts

    let plan = {
        request: $request
        parent: $parent
        state: $state
        key: $key
        revision: $revision
        range: $range
        note_session: $note_session
        note_command: (
            if $note_command != null {
                $note_command | path expand --strict
            }
        )
        background: $background
        fullscreen: $fullscreen
        if_open: $if_open
        json: $json
    }

    exec flock --exclusive ($state | path join $'($key).lock') $nu.current-exe --no-config-file $script open-locked ($plan | to json --raw)
}

def focus-review [pane: string, zoom: bool] {
    command-output [ty pane focus $pane] | ignore

    if $zoom {
        command-output [
            wezterm
            cli
            --no-auto-start
            zoom-pane
            --pane-id
            $pane
            --zoom
        ] | ignore
    }
}

def "main open-locked" [input: string] {
    let plan = $input | from json --strict
    let request = $plan.request
    let root = $request.root
    let record = $plan.state | path join $'($plan.key).json'
    if not $plan.background {
        let clients = command-output [ty clients] | from json --strict | get clients
        if ($clients | is-empty) { error make {msg: 'No attached WezTerm client.'} }
    }

    let panes = panes
    let owner = $panes | where {|pane| ($pane.pane_id | into string) == $plan.parent} | get -o 0

    if $owner == null { error make {msg: 'The invoking pane is no longer live.'} }

    let active = $panes | where {|pane|
        $pane.tab_id == $owner.tab_id and $pane.is_active? == true and $pane.is_floating? != true
    } | get -o 0

    # Keep the socket below the Unix-domain path limit, even with a long XDG path.
    let uid = ^id -u | str trim
    let socket_dir = '/tmp' | path join $'sysinit-diff-($uid)'

    if not ($socket_dir | path exists) {
        mkdir $socket_dir

        chmod 700 $socket_dir
    }

    let symlink = ^test -L $socket_dir | complete
    let ownership = ^stat -c '%u:%a' $socket_dir | complete

    if $symlink.exit_code == 0 or $ownership.exit_code != 0 or ($ownership.stdout | str trim) !~ $'^($uid):[0-7]?00$' {
        error make {msg: 'The diff socket directory is not private.'}
    }

    let socket = $socket_dir | path join $'($plan.key).sock'
    let saved = saved-pane $plan.state $plan.key
    let manual_turn = $request.review and not $plan.background and ($plan.range | is-not-empty)

    let prior = $panes | where pane_id == $saved.pane?
    let live = $prior | where tab_id == $owner.tab_id

    if ($live | is-not-empty) and ($socket | path exists) {
        let probe = rpc $socket 'getcwd()'

        if $probe.exit_code == 0 and ($probe.stdout | str trim | path expand) == $root {
            let keep_turn = $request.review and $plan.background and $saved.manual_turn? == true
            if not $keep_turn {
                let refresh = if $request.directory {
                    rpc $socket "execute('checktime | redraw')"
                } else if $request.review {
                    if ($plan.range | is-not-empty) { select-review $socket true $plan.range } else { select-review $socket true }
                } else {
                    let visible = rpc $socket $diffview_ready

                    if $visible.exit_code != 0 or ($visible.stdout | str trim) != '1' {
                        error make {msg: 'The diff editor has no active Diffview tab.'}
                    }

                    rpc $socket "execute('checktime | DiffviewRefresh')"
                }

                if $refresh.exit_code != 0 or ($request.review and $request.position == null and ($refresh.stdout | str trim) != '1') {
                    error make {msg: 'The diff editor could not refresh yet. Run /diff again.'}
                }
            }

            if $request.position != null { jump-to-source $socket $request.position $request.review }

            if $request.review {
                run-command [
                    ty
                    pane
                    publish
                    --tty
                    ($live.0.pane_id | into string)
                ] | ignore
            }

            if not $plan.background {
                $saved | upsert manual_turn $manual_turn | to json | save --force $record
                let cols = $live.0.size?.cols? | default 104
                let rows = $live.0.size?.rows? | default 20

                focus-review ($live.0.pane_id | into string) ($request.review and ($cols < 104 or $rows < 20))
            }

            if $plan.json {
                {pane_id: $live.0.pane_id, socket: $socket, reused: true} | to json --raw | print
            } else {
                print 'Reused the Neovim diff pane.'
            }

            return
        }
    }

    if $plan.if_open { return }

    if ($socket | path exists) {
        if $saved.root? == $root and ($prior | is-empty) and (rpc $socket 'getpid()').exit_code == 0 {
            let closing = (date now) + 1500ms

            while ($socket | path exists) and (date now) < $closing { sleep 50ms }
        }

        if ($socket | path exists) and (rpc $socket 'getpid()').exit_code == 0 {
            error make {msg: 'A live diff editor exists outside this tab; close it before opening another.'}
        }

        if ($socket | path exists) { rm $socket }
    }

    let state_home = $plan.state | path dirname

    let placement = if $request.review {
        review-placement $owner $plan.fullscreen
    } else {
        {direction: right, percent: '45', zoom: false}
    }

    let editor = (editor-command
        $request
        $socket
        $state_home
        $plan.revision
        $plan.note_session
        $plan.note_command
        $plan.range
        $placement.direction
    )

    let spawn_started = date now

    let pane = (command-output [
        ty
        pane
        spawn
        $plan.parent
        --direction
        $placement.direction
        --percent
        $placement.percent
        --cwd
        $root
        --
        ...$editor
    ]) | from json --strict | get pane_id

    review-timing 'pane-spawn' $spawn_started

    let readiness_started = date now

    if $plan.background {
        if $active != null { restore-focus $active $owner $pane }
    } else {
        focus-review $pane false
    }

    {
        pane: ($pane | into int)
        root: $root
        manual_turn: $manual_turn
    } | to json | save --force $record

    let deadline = (date now) + 4sec

    while (date now) < $deadline {
        if ($socket | path exists) {
            let ready = if $request.directory {
                rpc $socket 'getcwd()'
            } else if $request.review {
                select-review $socket false
            } else {
                rpc $socket $diffview_ready
            }

            let expected = if $request.directory { $root } else { '1' }

            if $ready.exit_code == 0 and ($ready.stdout | str trim) == $expected {
                review-timing 'editor-readiness' $readiness_started

                if $placement.zoom and not $plan.background {
                    focus-review $pane true
                }

                if $request.position != null { jump-to-source $socket $request.position $request.review }

                if $request.review {
                    run-command [ty pane publish --tty $pane] | ignore
                }

                if $plan.json {
                    {
                        pane_id: ($pane | into int)
                        socket: $socket
                        reused: false
                    } | to json --raw | print
                } else {
                    print 'Opened the Neovim diff pane.'
                }

                return
            }
        }

        sleep 50ms
    }

    if $plan.background and $active != null { restore-focus $active $owner $pane }

    error make {msg: 'The split opened, but Neovim did not expose its socket yet. Run /diff again.'}
}
