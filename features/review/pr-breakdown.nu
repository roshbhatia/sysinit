use ./pr-visual.nu diff-link
def escape [value: string] {
    $value | str replace --all '&' '&amp;' | str replace --all '<' '&lt;' | str replace --all '>' '&gt;' | str replace --all '"' '&quot;'
}

def section [title: string, body: string] {
    if $body != '' { $'<section><h2>($title)</h2>($body)</section>' } else { '' }
}

def entries [rows: list<any>, tag: string] {
    if ($rows | is-empty) { return '' }
    let items = $rows | each {|item|
        $'<li><strong>(escape $item.title)</strong><p>(escape $item.body)</p></li>'
    } | str join
    $'<($tag)>($items)</($tag)>'
}

export def breakdown-html [report: record, notes: record] {
    let repository = escape $report.repository
    let title = escape $report.title
    let url = escape $report.url
    let diff = escape $report.diff_url
    let files = $report.files | each {|file|
        $'<li><a href="(diff-link $report $file.path)"><code>(escape $file.path)</code></a><span><b class="add">+($file.additions)</b> <b class="del">−($file.deletions)</b></span></li>'
    } | str join
    let attention = $report.checks | where state in [FAILURE ERROR TIMED_OUT CANCELLED ACTION_REQUIRED]
    let checks = $report.checks | each {|check|
        let tone = if $check.state == SUCCESS { 'add' } else if $check.state in ($attention | get state) { 'del' } else { '' }
        $'<li>(escape $check.name)<b class="($tone)">(escape ($check.state | default "UNKNOWN"))</b></li>'
    } | str join
    let visual = if $notes.visual? != null {
        let links = $notes.visual.branches | each {|b| $'<li><a href="($b.url)">(escape $b.when) → (escape $b.then)</a> <code>(escape $b.file)</code></li>' } | str join
        let figure = if $notes.visual.image? == true {
            $'<img src="decision.png" alt="(escape $notes.visual.title)">'
        } else {
            $'<object type="image/svg+xml" data="decision.svg" aria-label="(escape $notes.visual.title)"><img src="decision.png" alt="(escape $notes.visual.title)"></object>'
        }
        $'<figure>($figure)<figcaption><ol>($links)</ol></figcaption></figure>'
    } else {
        ''
    }
    let overview = if $notes.summary != '' { $'<p class="summary">(escape $notes.summary)</p>' } else { '' }
    let ci = if $report.projection.status? == 'ready' { '<a href="ci.html">Open CI comparison</a>' } else { '' }
    [
        '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
        $'<title>($title) · #($report.number)</title>'
        '<style>
        :root { color-scheme: light dark; --accent: light-dark(#315c88, #a3c8f0); --line: light-dark(#dce3eb, #394653); --quiet: light-dark(#4e5e71, #a0afbf); }
        body { margin: 0; color: light-dark(#162435, #e1eaf5); background: light-dark(#f9fbfd, #131b24); font: 1rem/1.6 system-ui, sans-serif; }
        main { max-width: 48rem; margin: auto; padding: clamp(1.5rem, 6vw, 4.5rem) 1.5rem; overflow-wrap: anywhere; }
        header { border-bottom: 1px solid var(--line); padding-bottom: 1.75rem; }
        h1 { font-size: clamp(1.8rem, 4vw, 2.8rem); line-height: 1.15; letter-spacing: -.025em; margin: .4rem 0 .8rem; }
        h2 { font-size: 1.25rem; margin: 0 0 .75rem; }
        section { border-bottom: 1px solid var(--line); padding: 1.5rem 0; }
        p, ul, ol { margin: .5rem 0 0; }
        li { margin-block: .5rem; }
        li p { margin-top: .15rem; }
        .meta, footer { color: var(--quiet); font-size: .9rem; }
        .summary { font-size: 1.12rem; }
        .rows { padding: 0; list-style: none; }
        .rows li { display: flex; gap: 1rem; align-items: baseline; justify-content: space-between; }
        .rows span { color: var(--quiet); font-size: .85rem; white-space: nowrap; }
        nav { display: flex; flex-wrap: wrap; gap: 1rem; margin-top: 1rem; }
        figure {margin:1.5rem 0} object, img {width:100%;border-radius:.5rem} figcaption code {font-size:.8rem;color:var(--quiet)}
        .add {color:light-dark(#176345,#86d7b7)} .del {color:light-dark(#993d46,#ffabb3)}
        details {border-bottom:1px solid var(--line);padding:1rem 0} summary {cursor:pointer;font-weight:600}
        a { color: var(--accent); }
        footer { margin-top: 1.5rem; }
        </style>'
        $'<body><main><header><div class="meta">($repository) · #($report.number) · ($report.state) · ($report.changed_files) files</div><h1>($title)</h1>($overview)'
        $'<nav><a href="($url)">Open pull request</a><a href="($diff)">View GitHub diff</a>($ci)</nav></header>'
        $visual
        (
            if $report.projection.png? != null { '<figure><a href="ci.html"><img src="ci.png" alt="Changed GitHub Actions jobs"></a></figure>' }
        )
        (
            if not ($attention | is-empty) { section 'Checks needing attention' (
                $attention
                | each {|check| $'<p class="del">(escape $check.name) · (escape $check.state)</p>' }
                | str join
            ) }
        )
        (section 'Context' (entries $notes.enrichments 'ul'))
        (section 'Findings' (entries $notes.findings 'ul'))
        (section 'Reading order' (entries $notes.steps 'ol'))
        (
            $'<details><summary>Checks · ($report.checks | length)</summary>(if $checks == '' { '<p>No checks reported.</p>' } else { $'<ul class="rows">($checks)</ul>' })</details>'
        )
        (
            section 'Changed files' (
                if $files == '' { '<p>No changed files reported.</p>' } else { $'<ul class="rows">($files)</ul>' }
            )
        )
        $'<footer>Head <code>($report.head)</code> · ($report.unresolved_threads) unresolved threads</footer></main></body></html>'
    ] | compact | str join "\n"
}
