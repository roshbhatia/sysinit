def display-text [] {
    $in | default '' | ansi strip | str replace --all --regex '[[:cntrl:]]' ' ' | str trim
}

export def show-info [info: record, detail: bool] {
    if not $detail {
        return ($info.harnesses | each {|harness|
            {
                Harness: $harness.label
                Version: ($harness.runtime.version | default $harness.runtime.state)
                History: (if $harness.sessionProvider? != null { 'native' } else { '—' })
            }
        } | table --theme light --index false)
    }

    let harness = $info.harnesses.0
    let history = $info.history
    let skill_root = $harness.skillRoot?
    print $harness.label
    [
        {
            Setting: Version
            Value: ($harness.runtime.version | default $harness.runtime.state)
        }
        {Setting: Executable, Value: $harness.runtime.executable}
        {Setting: Model, Value: $history.model?}
        {Setting: Provider, Value: $history.provider?}
        {Setting: Instructions, Value: $harness.context?}
        {
            Setting: Skills
            Value: (
                if $skill_root != null {
                    $env.HOME | path join $skill_root
                }
            )
        }
        {
            Setting: Resume
            Value: (if ($harness.launch?.resumeArgs? | is-not-empty) {
            (['agents' $harness.name] ++ $harness.launch.resumeArgs | str join ' ') + ' <session-id>'
        })
        }
    ] | where Value != null | table --theme light --index false | print

    print ''
    print 'Recent sessions'
    if ($history.sessions | is-not-empty) {
        let width = try { (term size).columns } catch { 80 }
        for session in $history.sessions {
            let title = $session.title | display-text | if ($in | is-empty) { 'Untitled session' } else { $in }
            let limit = [
                24
                ($width - 2)
            ] | math max
            let label = if ($title | str length) > $limit {
                ($title | str substring 0..($limit - 2)) + '…'
            } else {
                $title
            }
            let date = try {
                $session.updated | into datetime | format date '%Y-%m-%d %H:%M'
            } catch {
                '—'
            }
            print $"  ($label)"
            if ($date | str length) + ($session.id | str length) + 6 <= $width {
                print $"    ($date)  ($session.id)"
            } else {
                print $"    ($date)"
                print $"    ($session.id)"
            }
        }
    } else {
        print (match $history.state {
            'reported' => 'None in this workspace'
            'unsupported' => 'Session history unavailable for this harness'
            'unavailable' => 'Harness unavailable'
            'timed_out' => 'Session query timed out'
            _ => 'Session query failed'
        })
    }
}
