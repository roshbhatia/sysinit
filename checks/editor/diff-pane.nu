use std/assert

def main [script: path, fixture: path] {
    let script = if ($script | path type) == dir {
        $script | path join review open.nu
    } else {
        $script
    } | path expand --strict

    let fixture = $fixture | path expand --strict
    let root = mktemp --directory --tmpdir-path /tmp | path expand --strict
    let bin = $root | path join bin
    let project = $root | path join project
    let plain = $root | path join 'plain directory'
    let home = $root | path join home

    mkdir $bin $project $plain $home

    for tool in [rex nvim] {
        let command = [
            'exec'
            ($nu.current-exe | to json --raw)
            '--no-config-file --stdin'
            ($fixture | to json --raw)
            $tool
            '"$@"'
        ] | str join ' '

        $"#!/bin/sh\n($command)\n" | save ($bin | path join $tool)

        chmod +x ($bin | path join $tool)
    }

    try {
        with-env {
            PATH: ($env.PATH | prepend $bin)
            REVIEW_FIXTURE: $root
            DIFF_ROOT: $project
            REX_BLOCK: 'block:7'
            HOME: $home
            XDG_STATE_HOME: ($root | path join state)
        } {
            ^git -C $project init --quiet '--template='
            [{block_id: 'block:7'}] | to json | save ($root | path join panes.json)
            let opened = ^$nu.current-exe --no-config-file $script --cwd $project --review | complete
            assert equal $opened.exit_code 0 $opened.stderr
            assert ($opened.stdout | str starts-with Opened)
            let split = open ($root | path join split.json)
            assert equal ($split | last) DiffviewOpen
            assert ($split | window 2 | any {|pair| $pair == [--split right] })
            assert ($split | window 2 | any {|pair| $pair == [--ratio '50'] })
            assert ($split | window 2 | any {|pair| $pair == [--cmd 'let g:sysinit_pr_review = v:true'] })
            let reused = ^$nu.current-exe --no-config-file $script --cwd $project | complete
            assert equal $reused.exit_code 0 $reused.stderr
            assert ($reused.stdout | str starts-with Reused)
            assert ($root | path join refreshed | path exists)
            assert ($root | path join activation.json | path exists)
            let other = with-env {REX_SERVER: other} {
                ^$nu.current-exe --no-config-file $script --cwd $project --if-open | complete
            }
            assert equal $other.exit_code 0 $other.stderr
            assert equal ($other.stdout | str trim) ''
            touch ($root | path join diffview-inactive)
            let inactive = ^$nu.current-exe --no-config-file $script --cwd $project | complete
            assert ($inactive.exit_code != 0)
            assert ($inactive.stderr | str contains 'no active Diffview tab')
            rm ($root | path join diffview-inactive)
            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)
            let refused = ^$nu.current-exe --no-config-file $script --cwd $project | complete
            assert ($refused.exit_code != 0)
            assert ($refused.stderr | str contains 'already owns this review')
            let index = ($split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($split | get $index)

            let linked = $project | path join "linked file.lua"

            'before' | save $linked

            ^git -C $project add -- 'linked file.lua'

            ^git -C $project -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture

            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)

            let clean_link = ^$nu.current-exe --no-config-file $script --cwd $project --allow-directory --file $linked --line 2 --column 3 | complete
            assert equal $clean_link.exit_code 0 $clean_link.stderr

            let clean_split = open ($root | path join split.json)
            assert equal ($clean_split | last) $linked
            let clean_index = ($clean_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($clean_split | get $clean_index)

            'after' | save --force $linked

            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)

            let changed_link = ^$nu.current-exe --no-config-file $script --cwd $project --allow-directory --file $linked --line 4 | complete
            assert equal $changed_link.exit_code 0 $changed_link.stderr

            let changed_split = open ($root | path join split.json)
            assert ($changed_split | window 2 | any {|pair| $pair == [--split right] })
            assert (($changed_split | last) | str contains 'require("diffview").open(')
            assert (not ('-u' in $changed_split))
            assert (open --raw ($root | path join source-jump.txt) | str contains '"line":4')
            let changed_index = ($changed_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($changed_split | get $changed_index)
            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)

            let second = $project | path join 'untracked.lua'
            'new file' | save $second
            let second_link = ^$nu.current-exe --no-config-file $script --cwd $project --allow-directory --file $second --json | complete
            assert equal $second_link.exit_code 0 $second_link.stderr
            assert (not ($second_link.stdout | from json | get reused))
            assert (open --raw ($root | path join source-jump.txt) | str contains 'untracked.lua')
            let second_split = open ($root | path join split.json)
            let second_index = ($second_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($second_split | get $second_index)
            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)

            # The whole worktree is a Diffview of the uncommitted changes.
            let review = ^$nu.current-exe --no-config-file $script --cwd $project | complete
            assert equal $review.exit_code 0 $review.stderr
            assert ($review.stdout | str starts-with Opened)
            let review_split = open ($root | path join split.json)
            assert equal ($review_split | last) 'DiffviewOpen HEAD'
            assert (not ($review_split | any {|arg| $arg | str contains reviewr }))
            rm --force ($root | path join refreshed)
            let review_retry = ^$nu.current-exe --no-config-file $script --cwd $project --review | complete
            assert equal $review_retry.exit_code 0 $review_retry.stderr
            assert ($review_retry.stdout | str starts-with Reused)
            assert ($root | path join refreshed | path exists)
            let review_index = ($review_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($review_split | get $review_index)

            let turn = '1234567890abcdef'
            let ref = $'refs/worktree/sysinit/turn-reviews/($turn)'
            let missing = ^$nu.current-exe --no-config-file $script --cwd $project --turn $turn | complete
            assert ($missing.exit_code != 0)
            assert ($missing.stderr | str contains 'recorded turn diff is unavailable')
            let before = ^git -C $project rev-parse 'HEAD^{tree}' | str trim
            ^git -C $project add -- 'linked file.lua'
            let after = ^git -C $project write-tree | str trim
            ^git -C $project update-ref $'($ref)/before' $before
            ^git -C $project update-ref $'($ref)/after' $after
            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)
            let snapshot = with-env {SYSINIT_REVIEW_TIMING: '1'} {
                ^$nu.current-exe --no-config-file $script --cwd $project --turn $turn --fullscreen | complete
            }
            assert equal $snapshot.exit_code 0 $snapshot.stderr
            assert equal ($snapshot.stderr | lines | each {|line| $line | from json | get phase }) [pane-spawn editor-readiness]
            let snapshot_split = open ($root | path join split.json)
            assert ('--split' not-in $snapshot_split)
            assert ($snapshot_split | window 2 | any {|pair| $pair == [--session 'block:7'] })
            # A turn is a Diffview of its two trees.
            assert equal ($snapshot_split | last) $'DiffviewOpen ($before)..($after)'
            let metadata = $root | path join state agent-diff links retention ($project | hash sha256)
            mkdir $metadata
            $turn | save ($metadata | path join last-completed)
            let snapshot_retry = ^$nu.current-exe --no-config-file $script --cwd $project --last-turn --background | complete
            assert equal $snapshot_retry.exit_code 0 $snapshot_retry.stderr
            assert ($snapshot_retry.stdout | str starts-with Reused)
            # A background request leaves a turn that was opened by hand in view.
            let reopened = $root | path join review-reopened.txt
            let working = ^$nu.current-exe --no-config-file $script --cwd $project --review --background --json | complete
            assert equal $working.exit_code 0 $working.stderr
            let same = $working.stdout | from json
            assert $same.reused
            assert equal $same.pane_id 'block:8'
            assert not ($reopened | path exists)
            let manual = ^$nu.current-exe --no-config-file $script --cwd $project --review --json | complete
            assert equal $manual.exit_code 0 $manual.stderr
            assert equal ($manual.stdout | from json | get pane_id) 'block:8'
            assert (open --raw $reopened | str contains "'DiffviewOpen HEAD'")
            let snapshot_index = ($snapshot_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($snapshot_split | get $snapshot_index)

            [{block_id: 'block:7'}] | to json | save --force ($root | path join panes.json)
            let directory = with-env {DIFF_ROOT: $plain} {
                ^$nu.current-exe --no-config-file $script --pane-id block:7 --cwd $plain | complete
            }
            assert equal $directory.exit_code 0 $directory.stderr
            let directory_split = open ($root | path join split.json)
            assert ($directory_split | window 2 | any {|pair| $pair == [--cwd $plain] })
            assert equal ($directory_split | where {|arg| $arg == $plain } | length) 1
            assert ('DiffviewOpen' not-in $directory_split)
            assert ($directory_split | any {|arg| $arg | str contains 'sysinit_workbench.directory_review'})
            let socket_index = ($directory_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($directory_split | get $socket_index)

            let note_command = $bin | path join 'workspace notes'
            let note_workspace = '11111111-2222-3333-4444-555555555555'
            touch $note_command
            let with_notes = with-env {DIFF_ROOT: $plain} {
                ^$nu.current-exe --no-config-file $script --pane-id block:7 --cwd $plain --note-session $note_workspace --note-command $note_command | complete
            }
            assert equal $with_notes.exit_code 0 $with_notes.stderr
            let note_split = open ($root | path join split.json)
            assert ($note_split | any {|arg|
                ['sysinit_workbench.directory_review' $note_command $note_workspace] | all {|piece| $arg | str contains $piece }
            })
            let note_socket = ($note_split | enumerate | where item == --listen | first | get index) + 1
            rm --force ($note_split | get $note_socket)
        }
    } catch {|failure|
        # Remove only this fixture's recorded socket, never other active editors.
        if ($root | path join split.json | path exists) {
            let split = open ($root | path join split.json)

            let index = (
                $split
                | enumerate
                | where item == --listen
                | first
                | get index
            ) + 1

            rm --force ($split | get $index)
        }

        rm --recursive --force $root

        error make $failure
    }

    rm --recursive --force $root

    print 'Diffview creation for a worktree and a turn, native flock, headless RPC, reuse and unborn HEAD passed'
}
