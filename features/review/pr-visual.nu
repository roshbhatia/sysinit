export def diff-link [pr: record, file: string, line?: int] {
    if $file not-in ($pr.files | get path) { error make {msg: $"File outside this PR: ($file)"} }
    let anchor = if $line != null { $"R($line)" } else { '' }
    $"https://github.com/($pr.repository)/compare/($pr.base)...($pr.head)#diff-($file | hash sha256)($anchor)"
}

# Node labels identify entities. Reusing a label joins paths at that entity.
def relationship-graph [
    pr: record
    title: string
    edges: list<record>
    output: path
] {
    if ($edges | is-empty) { error make {msg: 'A relationship graph requires edges'} }
    mut lines = [
        'digraph review {'
        'graph [bgcolor="#15212b", rankdir=LR, pad=0.25, nodesep=0.35, ranksep=0.38, dpi=144, labelloc=t, fontname="Helvetica Bold", fontsize=16, fontcolor="#eff5fa"];'
        $"label=($title | to json --raw);"
        'node [shape=box, style="rounded,filled", fontname="Helvetica", fontsize=12, margin="0.20,0.12", color="#648297", fillcolor="#253744", fontcolor="#eff5fa"];'
        'edge [fontname="Helvetica", fontsize=10, arrowsize=0.7];'
    ]
    mut links = []
    for edge in $edges {
        let status = $edge.status? | default context
        let style = match $status {
            added => 'color="#76dfc7", fontcolor="#a2f5dc", penwidth=2'
            removed => 'color="#ffaaa5", fontcolor="#ffc3be", style=dashed'
            context => 'color="#879da9", fontcolor="#c3d3dc"'
            _ => { error make {msg: $"Unknown graph edge status: ($status)"} }
        }
        for field in [from relation to] {
            let value = $edge | get -o $field
            if ($value | describe) != string or ($value | str trim | is-empty) { error make {msg: $"A graph edge needs a nonempty ($field)"} }
        }
        let mark = match $status {
            added => '+ '
            removed => '− '
            _ => ''
        }
        let label = $mark + $edge.relation
        let attrs = if $edge.file? != null {
            let url = diff-link $pr $edge.file $edge.line?
            let key = ($links | length) + 1
            $links = $links | append {key: $key, when: $edge.from, then: $"($label) → ($edge.to)", file: $edge.file, line: $edge.line?, url: $url}
            $"label=($'($key) · ($label)' | to json --raw), URL=($url | to json --raw), target=\"_top\""
        } else {
            if $status != context { error make {msg: 'A changed graph edge needs a file in the PR'} }
            $"label=($label | to json --raw)"
        }
        $lines = $lines | append $"($edge.from | to json --raw) -> ($edge.to | to json --raw) [($attrs), ($style)];"
    }
    render-graph ($lines | append '}') $output
    {title: $title, branches: $links}
}

def render-graph [lines: list<string>, output: path] {
    for format in [svg png] {
        $lines | str join "\n" | ^dot $"-T($format)" -o ($output | path join $"decision.($format)")
    }
}

export def review-visual [
    pr: record
    visual: record
    output: path
    context_dir: path
] {
    if $visual.edges? != null {
        if $visual.image? != null or $visual.branches? != null { error make {msg: 'Supply edges alone for a relationship graph'} }
        return (relationship-graph $pr $visual.title $visual.edges $output)
    }
    if $visual.image? == null and ($visual.branches? | is-empty) { error make {msg: 'A decision diagram requires branches'} }
    let branches = $visual.branches? | default [] | enumerate | each {|row|
        let item = $row.item
        let url = diff-link $pr $item.file $item.line?
        $item | merge {key: ($row.index + 1), url: $url}
    }
    if $visual.image? != null {
        let image = $context_dir | path join $visual.image | path expand --strict
        if (open --raw $image | bytes at 0..<8) != 0x[89 50 4e 47 0d 0a 1a 0a] { error make {msg: 'Expected a PNG review image'} }
        cp $image ($output | path join decision.png)
        return {title: $visual.title, branches: $branches, image: true}
    }
    let graph = [
        'digraph review {'
        'graph [bgcolor="#15212b", rankdir=LR, pad=0.35, nodesep=0.28, ranksep=0.55, dpi=144];'
        'node [shape=box, style="rounded,filled", fontname="Helvetica", fontsize=12, margin="0.20,0.14", color="#65839a", fillcolor="#253744", fontcolor="#f1f5f9"];'
        'edge [color="#7ba0ad", arrowsize=0.65];'
        $"start [label=($visual.title | to json --raw)];"
    ] ++ ($branches | each {|branch|
        let label = $"($branch.key)   ($branch.when)\n($branch.then)"
        let color = if $branch.changed? == true { '#075f56' } else { '#253744' }
        $"b($branch.key) [label=($label | to json --raw), fillcolor=\"($color)\", URL=($branch.url | to json --raw), target=\"_top\"]; start -> b($branch.key);"
    }) ++ ['}']
    render-graph $graph $output
    {title: $visual.title, branches: $branches}
}
