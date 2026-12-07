use std/assert

def main [
    emitter: path
    router: path
    probe: path
    ty: path
] {
    let root = mktemp --directory | path expand --strict
    let cwd = $root | path join 'work #1'

    mkdir $cwd

    let cwd = $cwd | path expand --strict
    let post = {hook_event_name: PostToolUse, cwd: $cwd, session_id: codex-fixture}

    let patch = ($post | merge {
        tool_name: apply_patch
        tool_response: "Exit code: 0\nOutput:\nSuccess. Updated the following files:\nM a.nu\nD b.nu"
    })

    let edit = $post | merge {session_id: claude-fixture, tool_name: Edit, tool_input: {file_path: 'a.nu'}}

    let failed = $patch | update tool_response {exit_code: 1}

    with-env {WEZTERM_PANE: '42', XDG_STATE_HOME: ($root | path join state)} {
        let uri = ^$emitter $cwd | str trim
        let stop = $post | update hook_event_name Stop
        assert equal ($patch | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($edit | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($stop | update session_id $edit.session_id | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($stop | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($failed | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($edit | update hook_event_name PostToolUseFailure | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($edit | update tool_name Bash | to json --raw | ^$emitter --hook | str trim) ''
        assert equal ($stop | to json --raw | ^$emitter --hook | str trim) ''
        $patch | to json --raw | ^$emitter --hook
        $stop | update hook_event_name UserPromptSubmit | to json --raw | ^$emitter --hook
        assert equal ($stop | to json --raw | ^$emitter --hook | str trim) ''

        assert ($uri =~ '^review://changes/work%20%231/[0-9a-f]{16}$')
        assert equal (^$emitter --resolve $uri | str trim) $cwd
        let id = $uri | split row '/' | last
        assert equal (^$emitter --resolve $"review://worktree/($id)" | str trim) $cwd
        assert equal (^$emitter --resolve $"review://($id)" | str trim) $cwd
        let unknown = ^$emitter --resolve 'review://worktree/0000000000000000' | complete
        assert ($unknown.exit_code != 0)

        let file_uri = $"file://($cwd | url encode)"
        ^lua $probe $router $uri $cwd $file_uri
    }

    with-env {WEZTERM_PANE: '', XDG_STATE_HOME: ($root | path join state)} {
        let repo = $root | path join sysinit
        let nested = $repo | path join nested
        let worktree = $root | path join 'review links'
        mkdir $nested
        ^git -C $repo init --quiet --initial-branch feature/review
        ^git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty --quiet -m fixture
        ^git -C $repo worktree add --quiet --detach $worktree
        let branch_link = ^$emitter $nested | str trim
        let worktree_link = ^$emitter $worktree | str trim
        assert ($branch_link =~ '^review://changes/sysinit/feature%2Freview/[0-9a-f]{16}$')
        assert ($worktree_link =~ '^review://changes/sysinit/review%20links/[0-9a-f]{16}$')
        assert equal (^$emitter --resolve $branch_link | str trim) ($repo | path expand --strict)
        assert equal (^$emitter --resolve $worktree_link | str trim) ($worktree | path expand --strict)

        let turn = $post | merge {cwd: $nested, hook_event_name: UserPromptSubmit}
        let stop = $turn | update hook_event_name Stop
        let edit = $patch | update cwd $nested
        'existing dirty file' | save ($repo | path join existing.txt)
        $turn | to json --raw | ^$emitter --hook
        'committed edit' | save ($repo | path join committed.txt)
        let first = $edit | update tool_response "Chunk ID: fixture\nOutput: Updated sample" | to json --raw | ^$emitter --hook --harness codex | from json
        assert equal ($first.systemMessage | lines | get 1) 'Review edit · 1 file'
        assert equal ($edit | to json --raw | ^$emitter --hook | str trim) ''
        ^git -C $repo add -- committed.txt
        ^git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m edit
        'uncommitted edit' | save ($repo | path join uncommitted.txt)
        let second = $edit | to json --raw | ^$emitter --hook | from json
        assert equal ($second.systemMessage | lines | get 1) 'Review edit · 1 file'
        let second_id = $second.systemMessage | lines | get 2 | split row '=' | last
        let second_ref = $'refs/worktree/sysinit/turn-reviews/($second_id)'
        assert equal (^git -C $repo diff --name-only $'($second_ref)/before' $'($second_ref)/after' -- | lines) [uncommitted.txt]
        let notice = $stop | to json --raw | ^$emitter --hook | from json
        assert equal ($notice.systemMessage | lines | get 1) 'Review turn edits · 2 files'
        let uri = $notice.systemMessage | lines | get 2
        assert ($uri =~ '^review://changes/sysinit/feature%2Freview/[0-9a-f]{16}\?turn=[0-9a-f]{16}$')
        assert equal (^$emitter --resolve $uri | str trim) $repo
        let id = $uri | split row '=' | last
        let ref = $'refs/worktree/sysinit/turn-reviews/($id)'
        assert equal (^git -C $repo diff --name-only $'($ref)/before' $'($ref)/after' -- | lines) [
            committed.txt
            uncommitted.txt
        ]
        'later edit' | save --force ($repo | path join uncommitted.txt)
        assert equal (^git -C $repo show $'($ref)/after:uncommitted.txt') 'uncommitted edit'
        assert equal (^git -C $repo diff --cached --name-only | str trim) ''
        assert equal (^git -C $repo ls-files --others --exclude-standard | lines) [
            existing.txt
            uncommitted.txt
        ]
        let lookup = ^$emitter --resolve $uri --json | from json
        assert equal $lookup {directory: $repo, turn: $id}
        let completed = $root | path join state agent-diff links retention ($repo | hash sha256) last-completed
        assert equal (open --raw $completed) $id

        let expired = $root | path join state agent-diff links retention ($repo | hash sha256) $second_id
        '2000-01-01T00:00:00+00:00' | save --force $expired
        ^$emitter $repo --prune
        let deleted = ^git -C $repo rev-parse --verify $'($second_ref)/before' | complete
        assert ($deleted.exit_code != 0)
        assert (($expired | path exists) == false)
        assert equal (^git -C $repo show $'($ref)/after:uncommitted.txt') 'uncommitted edit'

        $turn | to json --raw | ^$emitter --hook
        assert equal ($stop | to json --raw | ^$emitter --hook | str trim) ''

        ^lua $probe $router $uri $repo $"file://($repo | url encode)" $id

        let home_turn = $post | merge {cwd: $root, hook_event_name: UserPromptSubmit}
        let cross_repo_patch = $patch | merge {
            cwd: $root
            tool_input: {
                command: $"*** Begin Patch\n*** Add File: sysinit/nested/new/added.txt\n+added\n*** Add File: ($worktree)/second.txt\n+second\n*** End Patch"
            }
        }
        $home_turn | to json --raw | ^$emitter --hook --harness codex
        $cross_repo_patch | update hook_event_name PreToolUse | to json --raw | ^$emitter --hook --harness codex
        mkdir ($nested | path join new)
        'added' | save ($nested | path join new added.txt)
        'second' | save ($worktree | path join second.txt)
        let edit_notice = $cross_repo_patch | to json --raw | ^$emitter --hook --harness codex | from json
        assert equal ($edit_notice.systemMessage | lines | where {|line| $line == 'Review edit · 1 file' } | length) 2
        let home_stop = $home_turn | update hook_event_name Stop
        let completed = $home_stop | to json --raw | ^$emitter --hook --harness codex | from json
        let links = $completed.systemMessage | lines | where {|line| $line starts-with 'review://' }
        let resolved = $links | each {|link| ^$emitter --resolve $link --json | from json }
        assert equal ($resolved | get directory) [$repo $worktree]
        for item in ($resolved | zip ['nested/new/added.txt' second.txt]) {
            let revision = $'refs/worktree/sysinit/turn-reviews/($item.0.turn)'
            assert equal (^git -C $item.0.directory diff --name-only $'($revision)/before' $'($revision)/after' -- | lines) [$item.1]
        }
        assert equal ($home_stop | to json --raw | ^$emitter --hook --harness codex | str trim) ''

        let bin = $root | path join bin
        let requested = $root | path join requested
        let plan = $root | path join plan
        mkdir $bin
        '#!/bin/sh
if [ "$1" = shortcut ]; then
  if [ "${REVIEW_DISPATCH_PROBE:-}" = 1 ]; then
    printf "%s\n" "$@"
  else
    exec "$REVIEW_TY" "$@"
  fi
else
  printf "{\"address\":\"%s\"}\n" "$REVIEW_ADDRESS"
fi
' | save ($bin | path join ty)
        '#!/bin/sh
printf "%s\n" "$@" > "$REVIEW_REQUEST"
touch "$REVIEW_REQUEST.done"
' | save ($bin | path join agent-diff)
        "#!/bin/sh\nfor path do :; done\ncat \"$path\" > \"$REVIEW_PLAN\"\necho '{\"result\":\"/tmp/verdict.json\"}'\n" | save ($bin | path join leaf-pane)
        ^chmod +x ($bin | path join ty) ($bin | path join agent-diff) ($bin | path join leaf-pane)

        let address = $'pane:(("a" | fill --alignment center --character "a" --width 64)):42'
        with-env {WEZTERM_PANE: '42', PATH: ($env.PATH | prepend $bin), REVIEW_REQUEST: $requested, REVIEW_PLAN: $plan, REVIEW_TY: $ty, REVIEW_ADDRESS: $address} {
            let request = {address: $address, uri: $uri, fullscreen: true} | to json --raw | encode hex
            let routed = with-env {REVIEW_DISPATCH_PROBE: '1'} { ^$emitter --dispatch $request | lines }
            assert equal ($routed | first 4) [shortcut nvim review --context]
            assert equal ($routed | last 2) [--turn $id]
            assert equal ($routed.4 | decode hex | decode utf-8 | from json) {address: $address, fullscreen: true, cwd: $repo}
            let filename = "a 'quoted' plan.md"
            '# Fixture' | save ($repo | path join $filename)
            let request = {address: $address, provider: leaf, name: plan, cwd: $repo, path: $filename}
                | to json --raw | encode hex
            ^$emitter --dispatch $request | ignore
            assert equal (open --raw $plan) '# Fixture'
            $turn | to json --raw | ^$emitter --hook --harness codex --auto-open
            'manual review' | save --force ($repo | path join uncommitted.txt)
            let edit_notice = $edit | to json --raw | ^$emitter --hook --harness codex --auto-open | from json
            assert ($edit_notice.systemMessage | str contains 'Review edit')
            let edit_uri = $edit_notice.systemMessage | lines | get 2
            assert ((^$emitter --resolve $edit_uri --json | from json).turn != null)

            let turn_notice = $stop | to json --raw | ^$emitter --hook --harness codex --auto-open | from json
            assert ($turn_notice.systemMessage | str contains 'Review turn edits')
            let turn_uri = $turn_notice.systemMessage | lines | get 2
            assert ((^$emitter --resolve $turn_uri --json | from json).turn != null)

            let codex_plan = $stop | insert last_assistant_message "<proposed_plan>\n# Codex plan\n</proposed_plan>"
            let notice = $codex_plan | to json --raw | ^$emitter --hook --harness codex --auto-open | from json
            assert ($notice.systemMessage | str contains 'Plan opened in Leaf')
            assert equal (open --raw $plan) '# Codex plan'
            let transcript = $root | path join transcript.jsonl
            [
                {type: event_msg, payload: {type: task_started, turn_id: previous, collaboration_mode_kind: plan}}
                {type: response_item, payload: {role: assistant, phase: final_answer, content: [{type: output_text, text: "<proposed_plan>\n# Previous plan\n</proposed_plan>"}]}}
                {type: event_msg, payload: {type: task_started, turn_id: current, collaboration_mode_kind: plan}}
                {type: response_item, payload: {role: assistant, phase: final_answer, content: [{type: output_text, text: "<proposed_plan>\n# Recorded plan\n</proposed_plan>"}]}}
            ] | each {|entry| $entry | to json --raw } | str join "\n" | save $transcript
            let codex_stop = $stop | merge {transcript_path: $transcript, turn_id: current}
            $codex_stop | to json --raw | ^$emitter --hook --harness codex --auto-open | ignore
            assert equal (open --raw $plan) '# Recorded plan'
            let wrong_turn = $codex_stop | update turn_id previous
            assert equal ($wrong_turn | to json --raw | ^$emitter --hook --harness codex --auto-open | str trim) ''
            let claude_plan = {hook_event_name: PreToolUse, tool_name: ExitPlanMode, cwd: $repo, tool_input: {plan: '# Claude plan'}}
            let notice = $claude_plan | to json --raw | ^$emitter --hook --harness claude --auto-open | from json
            assert ($notice.systemMessage | str contains '/tmp/verdict.json')
            assert equal (open --raw $plan) '# Claude plan'
            assert not ($requested | path exists)
        }
    }
}
