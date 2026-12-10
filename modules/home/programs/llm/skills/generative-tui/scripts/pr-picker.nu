def main [--pane: string, --wait: string = '2min'] {
    let pull_requests = ^gh pr list --limit 30 --json number,title,isDraft,reviewDecision,statusCheckRollup | from json --strict

    if ($pull_requests | is-empty) {
        print 'No open pull requests'
        return
    }

    let candidates = $pull_requests | each {|pr|
        let checks = $pr.statusCheckRollup | default []
        let failed = $checks | where {|check|
            ($check.conclusion? | default '') in [FAILURE CANCELLED TIMED_OUT ACTION_REQUIRED] or ($check.state? | default '') in [FAILURE ERROR]
        } | length
        let pending = $checks | where {|check|
            ($check.status? | default 'COMPLETED') != 'COMPLETED' or ($check.state? | default 'SUCCESS') in [PENDING EXPECTED]
        } | length
        let review = if $pr.isDraft { 'draft' } else { $pr.reviewDecision | default '' | str replace --all '_' ' ' | str lowercase }
        let status = [
            $review
            (if $failed > 0 { $"($failed) failed" })
            (if $pending > 0 { $"($pending) pending" })
        ] | compact | where {|status| $status != '' } | str join ', '
        let label = if $status == '' { $pr.title } else { $"($pr.title) [($status)]" }
        {value: ($pr.number | into string), label: $"#($pr.number) ($label)"}
    }

    let directory = ^mktemp -d | str trim
    let items = $directory | path join items.json
    let spec = $directory | path join spec.json
    $candidates | to json | save $items
    ^terminal-ui picker 'Pull requests' $items | save $spec

    let target = if $pane != null { [--pane $pane] } else { [] }
    let view = ^ty shortcut tui open ...$target --cwd $env.PWD --wait $wait -- $spec | from json --strict
    let outcome = $view.outcome
    if $outcome.result == null or $outcome.exitCode != 0 { return }
    if $outcome.result not-in ($candidates | get value) {
        error make {msg: 'The selected pull request was not in the original results'}
    }

    ^ty shortcut leaf pr --pane $view.source_pane --cwd $env.PWD -- $outcome.result
}
