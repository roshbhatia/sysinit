export def diff-link [pr: record, file: string, line?: int] {
    if $file not-in ($pr.files | get path) { error make {msg: $"File outside this PR: ($file)"} }
    let anchor = if $line != null { $"R($line)" } else { '' }
    $"https://github.com/($pr.repository)/compare/($pr.base)...($pr.head)#diff-($file | hash sha256)($anchor)"
}

# Draw from the same branch records that drive the keyboard and browser links.
export def decision-visual [
    pr: record
    visual: record
    output: path
    context_dir: path
] {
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
    for format in [svg png] {
        $graph | str join "\n" | ^dot $"-T($format)" -o ($output | path join $"decision.($format)")
    }
    {title: $visual.title, branches: $branches}
}
