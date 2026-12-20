def respond [request: record, ere: path] {
    match $request.capability {
        picker.describe => { return {title: 'Namespace Devboxes'} }
        provider.validate => { return {ok: true} }
    }
    let targets = ^$ere devbox recent | from json --strict
    # Both lists are control-plane reads. Probing a box with exec or SSH wakes it.
    let inventory = try {
        ^$ere devbox list | from json --strict
    } catch {
        null
    }
    let active = try {
        ^nsc list --all --label nsc.purpose=devbox -o json | from json --strict | default [] | each {|vm| $vm.labels.'devbox.id' }
    } catch {
        null
    }
    let empty_workspace = $inventory != null and ($inventory | is-empty)
    let empty_message = 'No Devboxes in the selected Namespace workspace. Use devbox create to add one.'
    let boxes = $inventory | default [] | each {|box|
        let state = if $active == null { 'unknown' } else if $box.id in $active { 'running' } else { 'stopped' }
        {name: $box.name, id: $box.id, state: $state}
    }
    let choices = $targets | each {|target|
        let key = [$target.box ($target.agent? | default "") $target.session] | to json --raw | hash sha256
        let label = if ($target.thread? | is-empty) {
            $'($target.box) / terminal / ($target.session)'
        } else {
            $'($target.box) / ($target.agent) / ($target.thread)'
        }
        let state = $boxes | where {|box| $box.name == $target.box or $box.id == $target.box } | get -o 0.state | default unknown
        let attach = if ($target.thread? | is-empty) { [devbox attach -- $target.box $target.session] } else { [devbox attach --agent $target.agent -- $target.box $target.thread] }
        let items = [{id: $'attach-($key)', label: $label, title: $'Attach · ($label) · ($state)', state: $state, args: $attach, host: $target.box, agent: ($target.agent? | default ''), thread: ($target.thread? | default ''), resume: (if ($target.thread? | is-not-empty) { $'resume-($key)' } else { '' })}]
        if ($target.thread? | is-empty) { return $items }
        $items | append {id: $'resume-($key)', label: $label, title: $'Resume ($target.agent) · ($label)', state: resume, args: [devbox resume -- $target.box $target.agent $target.thread]}
    } | flatten
    let choices = $choices ++ ($boxes | each {|box|
        {id: $'box-($box.id)', label: $box.name, title: $'($box.name) · ($box.state)', state: $box.state, host: $box.name, args: [devbox attach -- $box.id]}
    })
    let choices = $choices | append {id: browse, label: 'Browse Devboxes', title: 'Browse Namespace terminals', state: browse, args: [devbox attach]}
    match $request.capability {
        agent-center.discover => {
            $choices | where state != resume | each {|choice|
                {
                    id: $choice.id
                    title: (if $choice.state == browse { $choice.title } else { $choice.label })
                    host: ($choice.host? | default 'Namespace')
                    workspace: ($choice.host? | default '')
                    agent: ($choice.agent? | default '')
                    session_id: ($choice.thread? | default '')
                    status: (if $choice.state == browse { 'available' } else { 'saved' })
                    reason: (if $choice.state != browse { $'Devbox ($choice.state)' } else if $empty_workspace { $empty_message } else { 'Select a Namespace terminal' })
                    terminal: {
                        attach: (if $choice.state == running { $choice.id } else { '' })
                        browse: (if $choice.state == browse { $choice.id } else { '' })
                        resume: ($choice.resume? | default '')
                    }
                }
            }
        }
        picker.list => {
            {
                items: ($choices | each {|choice|
                {id: $choice.id, search: $choice.title, segments: [{text: $choice.title, role: name}]}
            })
            }
        }
        picker.open | agent-center.terminal => {
            let choice = $choices | where id == $request.input.id | first
            if $choice.state == browse and $empty_workspace { error make {msg: $empty_message} }
            if $choice.state in [stopped unknown] {
                error make {
                    msg: $'Devbox state: ($choice.state). Select Resume for a saved agent or start the box explicitly.'
                }
            }
            if $request.capability == 'agent-center.terminal' { return ([$ere] ++ $choice.args) }
            {
                kind: spawn
                label: $'Namespace · ($choice.label)'
                cwd: $env.HOME
                command: ([$ere] ++ $choice.args)
                environment: {}
            }
        }
        _ => { error make {msg: 'Unknown Devbox picker operation'} }
    }
}

def main [ere: path] {
    let request = $in | from json --strict
    let result = try {
        {
            status: ok
            output: (respond $request $ere)
        }
    } catch {|err|
        {status: error, message: $err.msg}
    }
    $result | merge {version: provider/v1, kind: result, requestId: $request.requestId} | to json --raw
}
