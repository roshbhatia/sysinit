use std/assert
use ../lib/process.nu [checked-command with-fixture]

def main [hook: path] {
    with-fixture {|root|
        let repo = $root | path join repo
        mkdir $repo
        cd $repo

        checked-command git init --quiet '--template=' | ignore
        "one\n" | save code
        checked-command git add . | ignore
        checked-command git -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m base | ignore

        with-env {XDG_STATE_HOME: ($root | path join state), HOME: $root, REX_BLOCK: fixture} {
            let run = {|harness: string payload: record ...flags: string|
                $payload | insert cwd $repo | to json --raw | ^timeout 30s $hook --hook --harness $harness ...$flags | complete | get stdout | str trim
            }
            let edit = {|| "more\n" | save --append code }

            # Claude Code's payload, which Grok and Devin also send.
            assert equal (do $run grok {hook_event_name: UserPromptSubmit, session_id: turn, hookEventName: user_prompt_submit}) ''
            assert equal (do $run grok {hook_event_name: Stop, session_id: turn}) ''
            do $run grok {hook_event_name: UserPromptSubmit, session_id: turn} | ignore
            do $edit
            # A prompt sent while the turn runs does not start the turn again.
            do $run grok {hook_event_name: UserPromptSubmit, session_id: turn} | ignore
            let message = do $run grok {hook_event_name: Stop, session_id: turn} | from json --strict | get systemMessage | lines
            # Only Rex on macOS gets the clickable `.review` file; elsewhere the notice carries the link itself.
            if $nu.os-info.name == macos {
                assert equal $message.1 'Review turn edits · 1 file · ⌘-click below'
                assert ($message.2 =~ '^file://.+/agent-diff/open/[0-9a-f]{16}-[0-9a-f]{16}\.review$')
            } else {
                assert equal $message.1 'Review turn edits · 1 file'
                assert ($message.2 =~ '[0-9a-f]{16}\?turn=[0-9a-f]{16}$')
            }
            assert equal (do $run grok {hook_event_name: Stop, session_id: turn, reason: shutdown}) ''

            # Copilot names neither the event nor the session as Claude Code does.
            assert equal (do $run copilot {sessionId: turn} '--event-name' UserPromptSubmit) ''
            do $edit
            let progress = do $run copilot {sessionId: turn} '--event-name' Stop | lines | each {|line| $line | from json --strict }
            assert equal $progress.type [progress progress]
            assert ($progress.1.message =~ (if $nu.os-info.name == macos { '\.review$' } else { '\?turn=[0-9a-f]{16}$' }))

            # Antigravity reads strict replies and shows the link at the next prompt.
            let call = {|event: string number: int| do $run gemini {hookEventName: $event, conversationId: turn, invocationNum: $number} }
            assert equal (do $call PreInvocation 0) '{}'
            do $edit
            assert equal (do $call PreInvocation 1) '{}'
            assert equal (do $call Stop 0) '{}'
            let step = do $call PreInvocation 0 | from json --strict | get injectSteps.0.systemMessage
            assert equal $step.systemMessage ''
            assert ($step.metadata.user_markdown | str starts-with 'Review previous turn edits · 1 file')
            assert equal (do $call Stop 0) '{}'
            assert equal (do $call PreInvocation 0) '{}'
        }
    }
}
