use ../github/gh-pr-state.nu [github inspect]
use ./pr-breakdown.nu breakdown-html
use ./pr-projection.nu ci-projection

def canonical-url [text: string] {
    let match = $text | parse --regex '^https://github\.com/(?<owner>[a-zA-Z0-9_.-]+)/(?<repo>[a-zA-Z0-9_.-]+)/pull/(?<number>[1-9][0-9]*)(?:[/?#].*)?$' | first 1 | get 0?
    if $match == null { error make {msg: 'Expected a GitHub pull request URL'} }
    $"https://github.com/($match.owner)/($match.repo)/pull/($match.number)"
}

def review-target [selector: string, directory: path] {
    if ($selector | str starts-with 'https://') {
        return {
            url: (canonical-url $selector)
            directory: $directory
        }
    }

    let branch = $selector == '' or ($selector !~ '^[1-9][0-9]*$')
    let repo = if $branch and $selector != '' {
        $selector | path expand --strict
    } else {
        $directory
    }
    if ($repo | path type) != dir { error make {msg: 'Expected a Git checkout directory'} }

    cd $repo
    let root = ^git rev-parse --show-toplevel | str trim
    let selector_args = if $branch { [] } else { [$selector] }
    let url = github ((date now) + 20sec) pr view ...$selector_args --json url --jq .url | str trim
    {
        url: (canonical-url $url)
        directory: $root
    }
}

def summary [report: record] {
    let outcome = if $report.merge_commit != null {
        $"($report.state) at ($report.merge_commit)"
    } else {
        $report.state
    }

    let review = if ($report.review | is-empty) { 'none' } else { $report.review }
    [
        $"# PR ($report.number) · ($report.title)"
        $report.url
        ''
        $"($outcome) | Review ($review) | ($report.changed_files) changed files | ($report.unresolved_threads) unresolved threads"
        $"Base ($report.base)"
        $"Head ($report.head)"
    ] | str join "\n"
}

def check-lines [report: record] {
    let checks = $report.checks | each {|check| $"- ($check.state | default 'UNKNOWN') · ($check.name)" }
    if ($checks | is-empty) {
        'No checks reported'
    } else {
        $checks | str join "\n"
    }
}

def file-lines [report: record] {
    $report.files | each {|file| $"- ($file.path) +($file.additions) -($file.deletions)" } | str join "\n"
}

def projection-lines [result: record] {
    if $result.status != ready { return $"CI projection · ($result.reason)" }

    [
        $"CI comparison for ($result.workflow)"
        $"Comparison ($result.base) → ($result.head)"
        $"Interactive HTML · ($result.html)"
        (if $result.png != null { $"PNG · ($result.png)" })
        (if $result.preview_error != null { $"PNG preview · ($result.preview_error)" })
    ] | compact | str join "\n"
}

def notes-list [heading: string, rows: list<any>] {
    if ($rows | is-empty) { return '' }
    ([$"## ($heading)"] ++ ($rows | each {|row| $"**($row.title)**\n\n($row.body)" })) | str join "\n\n"
}

def review-view [report: record, notes: record, custom] {
    let passed = $report.checks | where state == SUCCESS | length
    let status = $"($report.state) · ($report.changed_files) files · ($passed) checks passed · ($report.unresolved_threads) open threads"
    let overview = [
        $notes.summary
        (notes-list 'Findings' $notes.findings)
        (notes-list 'Reading order' $notes.steps)
    ] | where {|line| $line != '' } | str join "\n\n"

    let walkthrough = if $overview == '' {
        []
    } else {
        [
            {value: walkthrough, label: Walkthrough, content: $overview}
        ]
    }
    let sections = $walkthrough ++ [
        {
            value: files
            label: Files
            content: (file-lines $report)
        }
        {
            value: checks
            label: Checks
            content: (check-lines $report)
        }
    ] ++ (if $report.projection != null {
        [{value: projection, label: 'CI graph', content: (projection-lines $report.projection)}]
    } else { [] })

    let content = if $custom != null {
        $custom
    } else {
        {
            root: tabs
            state: {section: $sections.0.value}
            elements: ({
                tabs: {
                    type: Tabs
                    props: {items: ($sections | select value label), value: {'$bindState': /section}}
                    children: ($sections | get value)
                }
            } | merge ($sections | reduce --fold {} {|section, elements|
                $elements | insert $section.value {
                    type: ScrollArea
                    props: {mode: markdown, content: $section.content}
                    children: []
                }
            }))
        }
    }

    {
        root: __review_frame
        state: (
            $content.state?
            | default {}
            | upsert review $report
            | upsert breakdownHint 'Enter  Open breakdown'
        )
        elements: ($content.elements | merge {
            __review_frame: {
                type: Stack
                props: {direction: vertical, padding: 1, gap: 1}
                children: [__review_title __review_status $content.root __review_open]
            }
            __review_title: {type: Text, props: {content: $"($report.repository) #($report.number) · ($report.title)", bold: true, wrap: true, size: 2}, children: []}
            __review_status: {type: Text, props: {content: $status, dim: true, size: 1}, children: []}
            __review_open: {type: Text, props: {content: {'$state': /breakdownHint}, tone: primary, size: 1}, children: []}
        })
    }
}

# Inspect a GitHub pull request from a URL or local Git checkout.
def main [
    selector?: string # PR URL, number, or checkout path. Omit for the current branch.
    --repo: path # Checkout to resolve a PR number or current branch against.
    --expect-head: string # Reject the review if the GitHub head SHA changed.
    --projection: string # Render a comparison of a changed workflow with ci.
    --context: path # Render agent walkthrough notes and an optional JSON Render view.
    --json # Print machine-readable PR evidence.
    --tui # Open the default interactive review in the current terminal.
    --beside # Open the review in a WezTerm split.
    --pane: string # Open the review beside this WezTerm pane.
    --cwd: path # Use this directory as the pane's working directory.
    --fullscreen # Open a floating pane when presenting in full screen.
] {
    if $projection != null and $projection != ci {
        error make {msg: 'The supported projection is ci'}
    }
    if $json and ($tui or $beside or $pane != null or $context != null) {
        error make {msg: '--json is for evidence. Use --context, --tui, or --pane to render it.'}
    }

    let target_pane = if $beside {
        $pane | default $env.WEZTERM_PANE?
    } else {
        $pane
    }
    if $beside and $target_pane == null {
        error make {msg: 'Pass --pane or run this command in a WezTerm pane'}
    }
    let pane_directory = if $repo == null and $cwd == null and $pane != null {
        ^ty pane context $pane | from json --strict | get pane.cwd | url parse | get path | url decode
    }
    let directory = (
        $repo
        | default $cwd
        | default $pane_directory
        | default $env.PWD
    ) | path expand --strict
    let target = review-target ($selector | default '') $directory
    let pr = inspect $target.url ((date now) + 40sec) --details
    if ([$pr.base $pr.head] | any {|sha| $sha !~ '^[0-9a-f]{40}$'}) {
        error make {msg: 'GitHub returned an invalid base or head revision'}
    }
    if $expect_head != null and $expect_head != $pr.head {
        error make {msg: $"PR head changed from ($expect_head) to ($pr.head)"}
    }

    let extra = if $context != null {
        let data = open --raw ($context | path expand --strict) | from json --strict
        if $data.head? != $pr.head {
            error make {msg: $"Review context must match current head ($pr.head)"}
        }
        if $data.breakdown? == null and $data.view? == null {
            error make {msg: 'Review context requires a breakdown or a JSON Render view'}
        }
        $data
    }
    let evidence = $pr | merge {
        version: 'sysinit.pr-review/v1'
        repository: ($target.url | str replace --regex '^https://github\.com/' '' | str replace --regex '/pull/[0-9]+$' '')
        diff_url: $"($target.url)/files"
    }
    let render = $tui or $target_pane != null or $extra != null
    let output = if $projection != null or $render {
        ^mktemp -d | str trim
    }
    let result = if $projection == ci { ci-projection $evidence $output }
    let report = $evidence | insert projection $result

    if $projection != null or $extra != null {
        let current = github ((date now) + 20sec) pr view $target.url --json baseRefOid,headRefOid | from json --strict
        if $current.headRefOid != $pr.head or $current.baseRefOid != $pr.base {
            error make {msg: 'PR revisions changed while preparing the review. Run pr-review again.'}
        }
    }

    if $json {
        $report | to json --raw | print
    } else if $render {
        let notes = {
            summary: ''
            findings: []
            steps: []
        } | merge ($extra.breakdown? | default {})
        let breakdown = $output | path join breakdown.html
        breakdown-html $report $notes | save $breakdown
        let spec = $output | path join review.json
        review-view $report $notes $extra.view? | to json | save $spec
        if $target_pane != null {
            let layout = if $fullscreen { [--fullscreen] } else { [] }
            ^terminal-ui-present --pane $target_pane --cwd $target.directory --breakdown $breakdown ...$layout -- $spec
        } else {
            ^terminal-ui review $spec $breakdown
        }
    } else {
        print (summary $report)
        print $"\n## Checks\n(check-lines $report)"
        print $"\n## Changed files\n(file-lines ($report | update files {|row| $row.files | first 20 }))"
        print $"\nDiff · ($report.diff_url)"
        print $"Leaf · leaf pr ($report.url)"
        if $result != null { print (projection-lines $result) }
    }
}
