use ../github/gh-pr-state.nu [github inspect]
use ./pr-visual.nu [review-visual diff-link]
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

def walkthrough-notes [notes: record] {
    [
        $notes.summary
        (if $notes.visual? != null {
            ([$"## ($notes.visual.title)"] ++ ($notes.visual.branches | each {|b| $"**($b.key) · ($b.when)** → ($b.then)" })) | str join "\n\n"
        })
        (notes-list 'Context' $notes.enrichments)
        (notes-list 'Findings' $notes.findings)
        (notes-list 'Reading order' $notes.steps)
    ] | compact | where {|line| $line != '' } | str join "\n\n"
}

def review-view [
    report: record
    notes: record
    custom
    graph_text
] {
    let passed = $report.checks | where state == SUCCESS | length
    let status = $"($report.state) · ($report.changed_files) files · ($passed) checks passed · ($report.unresolved_threads) open threads"
    let overview = walkthrough-notes $notes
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
        [{value: projection, label: 'CI graph', content: ($graph_text | default (projection-lines $report.projection))}]
    } else { [] })

    let content = if $custom != null {
        $custom
    } else {
        {
            root: tabs
            state: {
                section: (
                    if $overview == '' and $report.projection.status? == ready { 'projection' } else { $sections.0.value }
                )
            }
            elements: ({
                tabs: {
                    type: Tabs
                    props: {items: ($sections | select value label), value: {'$bindState': /section}}
                    children: ($sections | get value)
                }
            } | merge ($sections | reduce --fold {} {|section, elements|
                if $section.value == files and not ($report.files | is-empty) {
                    let rows = $report.files | each {|file|
                        {value: $file.path, cells: [$file.path $"+($file.additions)" $"−($file.deletions)"]}
                    }
                    return ($elements | insert files {type: Table, props: {
                        columns: [{label: Path} {label: Added, width: 8} {label: Removed, width: 8}]
                        rows: $rows
                        highlighted: {'$bindState': /file}
                    }, children: []})
                }
                $elements | insert $section.value {
                    type: ScrollArea
                    props: {mode: (if $section.value == projection { 'plain' } else { 'markdown' }), content: $section.content}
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
            | upsert file ($report.files | get 0.path?)
            | upsert breakdownHint (((if $custom == null { 'h/l Tabs · j/k Move · q Quit · ' } else { '' }) + 'Enter  Read breakdown · d File · v PR') + (if $notes.visual? != null or $report.projection.status? == ready { ' · g Graph · b Browse' } else { '' }) + (if not ($notes.visual.branches? | is-empty) { $' · 1–([9 ($notes.visual.branches | length)] | math min) Diff' } else { '' }))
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
    --workflow: string # Select the changed workflow for a CI comparison.
    --context: path # Render agent walkthrough notes and an optional JSON Render view.
    --json # Print machine-readable PR evidence.
    --tui # Open the default interactive review in the current terminal.
    --artifacts # Print paths to the rendered walkthrough, graph and terminal spec as JSON.
    --browser # Open the projection explicitly in Leaf Browser on macOS or the desktop browser on Linux.
    --open # Open the interactive review in this terminal (alias for --tui).
] {
    if $workflow != null and $projection != ci { error make {msg: '--workflow requires --projection ci'} }
    if $projection != null and $projection != ci {
        error make {msg: 'The supported projection is ci'}
    }
    if ([$json $tui $artifacts $open $browser] | where {|flag| $flag } | length) > 1 or ($json and $context != null) {
        error make {
            msg: 'Choose one output: --json, --artifacts, --browser, or --tui. Context applies to rendered output.'
        }
    }
    let directory = ($repo | default $env.PWD) | path expand --strict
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
    let render = $tui or $artifacts or $open or $browser or $extra != null or (not $json and (is-terminal --stdin) and (is-terminal --stdout))
    let output = if $projection != null or $render {
        ^mktemp -d | str trim
    }
    let result = if $projection == ci { ci-projection $evidence $output $workflow }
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
        let input = {
            summary: ''
            findings: []
            steps: []
        } | merge ($extra.breakdown? | default {})
        let visual = if $input.visual? != null { review-visual $report $input.visual $output ($context | path expand | path dirname) }
        let enrichments = {
            goal: Goal
            change: Change
            why: Rationale
            impact: Impact
        } | transpose key title | each {|field|
            let body = $input.enrichments? | default {} | get -o $field.key
            if $body != null and $body != '' { {title: $field.title, body: $body} }
        }
        let notes = $input | merge {visual: $visual, enrichments: $enrichments}
        let targets = $report.files | reduce --fold {} {|file, acc| $acc | upsert ([$file.path] | into cell-path) (diff-link $report $file.path) }
        let preview = if $visual != null {
            $output | path join decision.png
        } else {
            $result.png?
        }
        let graph_text = if $input.visual?.edges? != null {
            let arrows = $input.visual.edges | each {|edge|
                let mark = match ($edge.status? | default context) { added => '+ ', removed => '− ', _ => '  ' }
                $"($mark)($edge.from) ── ($edge.relation) → ($edge.to)"
            } | str join (char nl)
            let nodes = $input.visual.nodes? | default {} | transpose symbol node | each {|entry| $"($entry.symbol) · ($entry.node.detail)" }
            [
                $arrows
                ($nodes | str join (char nl))
            ] | where {|part| $part != '' } | str join "\n\n"
        } else if $result.status? == ready {
            let comparison = open $result.data
            let before = $comparison.before.extraction.relationships
            let after = $comparison.after.extraction.relationships
            let old_ids = $before | get -o id | default []
            let new_ids = $after | get -o id | default []
            ($before | where {|edge| $edge.id not-in $new_ids }) ++ $after | each {|edge|
                let mark = if $edge.id not-in $new_ids { '− ' } else if $edge.id not-in $old_ids { '+ ' } else { '  ' }
                $"($mark)($edge.from) ── ($edge.kind) → ($edge.to)"
            } | str join (char nl)
        } else if $visual != null {
            $visual.branches | each {|branch| $"($branch.when) → ($branch.then)" } | str join (char nl)
        }
        let graph_file = if $graph_text != null {
            let path = $output | path join graph.txt
            [$visual.title? $result.workflow? $graph_text] | compact | str join (char nl) | save $path
            $path
        }
        let page = if $visual != null {
            if $visual.image? == true {
                $preview
            } else {
                $output | path join decision.svg
            }
        } else {
            $result.html?
        }
        {
            url: $report.url
            base: $report.base
            head: $report.head
            files: $targets
            branches: ($visual.branches? | default [])
            page: $page
            graph: $graph_file
            image: $preview
        } | to json | save ($output | path join targets.json)
        let breakdown = $output | path join breakdown.html
        breakdown-html $report $notes | save $breakdown
        let text = $output | path join breakdown.md
        [
            (summary $report)
            (walkthrough-notes $notes)
            $graph_text
            "## Changed files"
            (file-lines $report)
            "## Checks"
            (check-lines $report)
        ] | compact | str join "\n\n" | save $text
        let spec = $output | path join review.json
        review-view $report $notes $extra.view? $graph_text | to json | save $spec
        if $artifacts {
            {
                breakdown: $breakdown
                text: $text
                spec: $spec
                image: $preview
                page: $page
                graph: $graph_file
                directory: $target.directory
            } | to json --raw | print
        } else if $browser {
            if $page == null { error make {msg: 'Select a CI projection or supply a graph in the walkthrough context'} }
            browse-projection $page
        } else {
            if $graph_file != null and not (graph-screen $graph_file $preview $page) { return }
            ^terminal-ui review $spec $text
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

def browse-projection [file: path] {
    let path = $file | path expand --strict
    if $nu.os-info.name == macos {
        ^leaf browser $path
    } else if $env.DISPLAY? != null or $env.WAYLAND_DISPLAY? != null {
        ^xdg-open $path
    } else {
        print $"No graphical browser session on this host. Projection: ($path)"
    }
}

def 'main browse' [file: path] { browse-projection $file }

def bounded-offset [position: int, maximum: int] {
    if $maximum <= 0 or $position < 0 { 0 } else if $position > $maximum { $maximum } else { $position }
}

# The cropped views overlap so adjacent jobs stay visible while moving.
def graph-screen [text: path, image, page] {
    let graphical = $image != null and ($env.TERM_PROGRAM? == iTerm.app or $env.REX_BLOCK? != null)
    # Rex draws Kitty graphics; iTerm has its own inline image protocol.
    let protocol = if $env.REX_BLOCK? != null { '-pk' } else { '-pi' }
    let lines = if $graphical {
        []
    } else {
        open --raw $text | lines
    }
    let longest = $lines | each { str length } | append 0 | math max
    let anchors = [
        [NorthWest North NorthEast]
        [West Center East]
        [SouthWest South SouthEast]
    ]
    mut x = if $graphical { 1 } else { 0 }
    mut y = $x
    mut detail = false
    mut notice = ''
    print --no-newline (ansi -e '?1049h')
    try {
        loop {
            let size = term size
            let rows = [
                1
                ($size.rows - 3)
            ] | math max
            let geometry = $"($size.columns)x($rows)"
            $x = bounded-offset $x (if $graphical { 2 } else { $longest - $size.columns })
            $y = bounded-offset $y (if $graphical { 2 } else { ($lines | length) - $rows })
            print --no-newline $"(ansi cls)(ansi home)"
            if $graphical {
                if $detail {
                    let anchor = $anchors | get $y | get $x
                    ^magick $image -gravity $anchor -crop '50%x50%+0+0' +repage png:- | ^timg $protocol -U -g $geometry -
                } else {
                    ^timg $protocol -U -g $geometry $image
                }
            } else {
                let start = $x
                print (
                    $lines
                    | skip $y
                    | first $rows
                    | each {|line| $line | str substring ($start..<($start + $size.columns)) }
                    | str join (char nl)
                )
            }
            let move = if not $graphical { 'hjkl Scroll' } else if $detail { 'hjkl Pan  z Fit' } else { 'hjkl Inspect  z Zoom' }
            let browse = if $page == null { '' } else if $nu.os-info.name == macos { '  b Leaf (Ctrl+Q returns)' } else { '  b Browse' }
            let footer = [
                1
                ($size.rows - 1)
            ] | math max
            let hint = $"($move)  Enter Review($browse)  q Back"
            print --no-newline $"(ansi -e $'($footer);1H')($hint | str substring 0..<$size.columns)"
            if $notice != '' { print --no-newline $"(ansi -e $'($size.rows);1H')($notice)" }
            loop {
                let event = input listen --types [key resize] | select --optional type key_type code modifiers
                if $event.type == resize { break }
                if $event.key_type == release or not ($event.modifiers | is-empty) { continue }
                match $event.code {
                    enter => { return true }
                    q | esc => { return false }
                    b => {
                        if $page == null { continue }
                        print --no-newline (ansi -e '?1049l')
                        $notice = try {
                            browse-projection $page
                            ''
                        } catch {|err|
                            $err.msg
                        }
                        print --no-newline (ansi -e '?1049h')
                    }
                    z | '0' => {
                        $detail = $graphical and $event.code == z and not $detail
                        $x = if $graphical { 1 } else { 0 }
                        $y = $x
                    }
                    h | j | k | l | left | down | up | right => {
                        let dx = match $event.code {
                            h | left => -1
                            l | right => 1
                            _ => 0
                        }
                        let dy = match $event.code {
                            k | up => -1
                            j | down => 1
                            _ => 0
                        }
                        $x += $dx * (if $graphical { 1 } else { 8 })
                        $y += $dy
                        $detail = $graphical
                    }
                    _ => { continue }
                }
                break
            }
        }
    } finally {
        print --no-newline (ansi -e '?1049l')
    }
}

def 'main graph' [text: path, --image: path, --page: path] {
    graph-screen $text $image $page | ignore
}

# Open the changed hunk at an immutable comparison in Hunk.
def 'main patch' [
    url: string
    base: string
    head: string
    file: string
    line?: int
] {
    let target = canonical-url $url | url parse | get path | split row '/' | skip 1
    if ([$base $head] | any {|rev| $rev !~ '^[0-9a-f]{40}$'}) { error make {msg: 'Expected full Git revisions'} }
    let data = github ((date now) + 20sec) api $"repos/($target.0)/($target.1)/compare/($base)...($head)" | from json
    let entry = $data.files | where filename == $file | get 0?
    if $entry.patch? == null { error make {msg: $"GitHub has no text patch for ($file). Use v for the full PR diff."} }
    let groups = $entry.patch | split row "\n@@ " | enumerate | each {|g| (if $g.index == 0 { $g.item } else { $"@@ ($g.item)" }) | lines }
    let matched = if $line != null {
        $groups | where {|group|
            let range = $group.0 | parse --regex '\+(?<start>\d+)(?:,(?<count>\d+))? @@' | get 0?
            if $range == null { return false }
            let start = $range.start | into int
            let count = if ($range.count | is-empty) { 1 } else { $range.count | into int }
            $line >= $start and $line < $start + $count
        }
    } else {
        $groups
    }
    if ($matched | is-empty) { error make {msg: $"Line ($line) is outside the changed hunks in ($file)"} }
    let before = $entry.previous_filename? | default $file
    let patch = [$"diff --git a/($before) b/($file)" $"--- a/($before)" $"+++ b/($file)"] ++ ($matched | flatten)
    let temp = ^mktemp -d | str trim
    let path = $temp | path join review.patch
    $patch | str join (char nl) | save $path
    ^hunk patch --no-watch $path
}
