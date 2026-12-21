# Antigravity runs PreInvocation before every model call; the first one of a
# turn stands for the submitted prompt.
def event-name [event: record, harness: string] {
    let name = $event.hook_event_name? | default $event.hookEventName?
    if $harness == gemini and $name == PreInvocation {
        if ($event.invocationNum? | default 0) == 0 { 'UserPromptSubmit' }
    } else {
        $name
    }
}

export def normalize [event: record, harness: string] {
    let phase = match (event-name $event $harness) {
        UserPromptSubmit => 'start'
        Stop => 'stop'
        PreToolUse => {
            # An edit can land in a repository other than the prompt's, so its
            # baseline is taken before the first edit there.
            let edits = match $harness {
                codex => { $event.tool_name? == 'apply_patch' }
                claude => { $event.tool_name? in [Edit Write MultiEdit NotebookEdit] }
                _ => { false }
            }
            if not $edits { return }
            'before-edit'
        }
        PostToolUse => {
            let tool = $event.tool_name?

            let edits = match $harness {
                codex => { $tool == 'apply_patch' }
                claude => { $tool in [Edit Write MultiEdit NotebookEdit] }
                _ => { $tool in [apply_patch Edit Write MultiEdit NotebookEdit] }
            }

            if not $edits { return }

            let response = $event.tool_response?

            let failed = if ($response | describe) =~ '^record' {
                ($response.exit_code? | default 0) != 0 or $response.success? == false or $response.status? == 'failed'
            } else {
                false
            }

            if $failed { return }

            'edit'
        }
        _ => { return }
    }

    let session = $event.session_id? | default $event.sessionId? | default $event.conversationId? | default ''

    if $session == '' { return }

    {
        phase: $phase
        cwd: ($event.cwd? | default $env.PWD)
        session: $session
    }
}

def proposed-plan [message: string] {
    $message
    | str trim
    | parse --regex '(?s)^<proposed_plan>\r?\n(?<plan>.+)\r?\n</proposed_plan>$'
    | get 0?.plan?
}

def codex-transcript-plan [path: path, turn: string] {

    # Codex removes proposed-plan blocks from the Stop message but retains its raw response.
    let records = ^tail -n 128 -- $path
    | lines
    | compact
    | where {|line| ($line | str contains 'task_started') or ($line | str contains '<proposed_plan>') }
    | each {|line| try { $line | from json --strict } }
    | reverse
    let start = $records | where {|item| $item.type? == event_msg and $item.payload.type? == task_started } | first 1 | get 0?
    if $start.payload.turn_id? != $turn or $start.payload.collaboration_mode_kind? != plan { return }

    let response = $records
    | take while {|item| not ($item.type? == event_msg and $item.payload.type? == task_started) }
    | where {|item| $item.type? == response_item and $item.payload.role? == assistant and $item.payload.phase? == final_answer }
    | first 1
    | get 0?.payload?
    if $response != null {
        proposed-plan (
            $response.content
            | where type == output_text
            | get text
            | str join
        )
    }
}

export def finished-plan [event: record, harness: string] {
    if $harness == claude and $event.hook_event_name? == PreToolUse and $event.tool_name? == ExitPlanMode {
        return $event.tool_input.plan?
    }
    if $harness == codex and $event.hook_event_name? == Stop and $event.stop_hook_active? != true {
        let inline = proposed-plan ($event.last_assistant_message? | default '')
        if $inline != null { return $inline }
        let transcript = $event.transcript_path?
        let turn = $event.turn_id?
        if $transcript != null and $turn != null and ($transcript | path type) == file {
            codex-transcript-plan $transcript $turn
        }
    }
}
