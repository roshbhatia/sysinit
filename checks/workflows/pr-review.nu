use std/assert

def render [
    script: path
    url: string
    checkout: path
    ...options: string
] {
    let bundle = ^nu --no-config-file $script $url --repo $checkout --artifacts ...$options | from json --strict
    ^terminal-ui check $bundle.spec
    open $bundle.spec | insert html (open --raw $bundle.breakdown) | insert image $bundle.image
}

def main [script: path] {
    let work = mktemp --directory | path expand --strict
    let bin = $work | path join bin
    let checkout = $work | path join 'another checkout'
    mkdir $bin $checkout
    ^git -C $checkout init --quiet
    cd $work

    let url = 'https://github.com/example/another-repo/pull/37'
    let base = '1111111111111111111111111111111111111111'
    let head = '2222222222222222222222222222222222222222'
    let merge = '3333333333333333333333333333333333333333'
    let payload = {
        url: $url
        number: 37
        title: 'Add a feature'
        state: MERGED
        isDraft: false
        headRefOid: $head
        baseRefOid: $base
        mergeCommit: {oid: $merge}
        mergedAt: '2026-12-11T00:00:00Z'
        reviewDecision: APPROVED
        mergeStateStatus: UNKNOWN
        statusCheckRollup: [
            {name: tests, conclusion: SUCCESS}
        ]
        changedFiles: 1
        files: [
            {path: README.md, additions: 2, deletions: 1}
        ]
    }
    let data = $work | path join pr.json
    $payload | to json | save $data

    let gh = $bin | path join gh
    '#!/bin/sh
case "$*" in
    "pr view 37 --json url --jq .url"|"pr view --json url --jq .url")
        test "$PWD" = "$REVIEW_CHECKOUT" || exit 9
        printf "%s\n" "$REVIEW_URL"
        ;;
    "pr view $REVIEW_URL --json baseRefOid,headRefOid")
        cat "${REVIEW_FRESH:-$REVIEW_DATA}"
        ;;
    "pr view $REVIEW_URL --json "*)
        cat "$REVIEW_DATA"
        ;;
    "api repos/example/another-repo/compare/"*) cat "$REVIEW_CHECKOUT/compare.json" ;;
    *) exit 10 ;;
esac
' | save $gh
    chmod +x $gh

    {
        files: [
            {filename: README.md, patch: "@@ -1 +1 @@\n-before\n+after\n@@ -12 +12 @@\n-old\n+new"}
        ]
    } | to json | save ($checkout | path join compare.json)
    '#!/bin/sh
cat "$3"
' | save ($bin | path join hunk)
    chmod +x ($bin | path join hunk)
    with-env {PATH: ($env.PATH | prepend $bin), REVIEW_URL: $url, REVIEW_DATA: $data, REVIEW_CHECKOUT: $checkout} {
        let patch = ^nu --no-config-file $script patch $url $base $head README.md 12
        assert ($patch | str contains '@@ -12 +12 @@')
        assert not ($patch | str contains '@@ -1 +1 @@')
        let outside = ^nu --no-config-file $script patch $url $base $head README.md 8 | complete
        assert ($outside.exit_code != 0)
        let external = ^nu --no-config-file $script $"($url)/files?view=split" --json | from json --strict
        assert equal $external.repository 'example/another-repo'
        assert equal $external.diff_url $"($url)/files"
        assert equal $external.base $base
        assert equal $external.head $head
        assert equal $external.merge_commit $merge
        assert equal $external.checks [{name: tests, state: SUCCESS}]
        assert equal $external.files $payload.files
        assert equal (^nu --no-config-file $script 37 --repo $checkout --json | from json --strict) $external
        assert equal (^nu --no-config-file $script $checkout --json | from json --strict) $external

        let projection = ^nu --no-config-file $script $url --json --projection ci | from json --strict | get projection
        assert equal $projection.status unavailable
        let multiple = $work | path join workflows.json
        let workflows = ['.github/workflows/build.yml' '.github/workflows/deploy.yml']
        $payload | update files ($workflows | each {|path| {path: $path, additions: 1, deletions: 0} }) | to json | save $multiple
        with-env {REVIEW_DATA: $multiple} {
            let ambiguous = ^nu --no-config-file $script $url --json --projection ci | from json | get projection
            assert equal $ambiguous.status unavailable
            assert equal $ambiguous.workflows $workflows
            let invalid = ^nu --no-config-file $script $url --json --projection ci --workflow README.md | complete
            assert ($invalid.exit_code != 0)
        }
        let rendered = render $script $url $checkout
        assert equal $rendered.elements.tabs.children [files checks]
        assert ($rendered.state.breakdownHint | str contains 'Enter  Read breakdown')
        assert ($rendered.html | str contains 'Add a feature')
        assert equal $rendered.state.review $external

        let context = $work | path join context.json
        let view = {
            root: heading
            state: {finding: 'Document the example', review: {head: 'stale copied evidence'}}
            elements: {
                heading: {type: Text, props: {content: {'$state': '/review/title'}}, children: []}
            }
        }
        {head: $head, view: $view} | to json | save $context
        let dynamic = render $script $url $checkout "--context" $context
        assert equal $dynamic.state.finding $view.state.finding
        assert equal $dynamic.state.review $external
        assert equal $dynamic.elements.heading $view.elements.heading

        let breakdown = {
            summary: 'Renders <script> as text'
            steps: [{title: 'Start in README.md', body: 'Read the example.'}]
        }
        {head: $head, breakdown: $breakdown} | to json | save --force $context
        let guided = render $script $url $checkout "--context" $context
        assert ($guided.elements.walkthrough.props.content | str contains 'Start in README.md')
        assert ($guided.html | str contains 'Renders &lt;script&gt; as text')
        assert ($guided.html | str contains 'Start in README.md')

        let edges = [
            {from: entry, relation: calls, to: router}
            {from: router, relation: calls, to: new, status: added, file: README.md, line: 12}
            {from: router, relation: calls, to: old, status: removed, file: README.md}
        ]
        let graph = $breakdown | insert visual {title: 'Changed dispatch', edges: $edges, nodes: {new: {status: added, detail: 'Writes <answer> & exits'}}}
        {head: $head, breakdown: $graph} | to json | save --force $context
        let diagram = render $script $url $checkout "--context" $context
        let svg = open --raw ($diagram.image | path dirname | path join decision.svg)
        assert ($svg | str contains 'router&#45;&gt;new')
        assert ($svg | str contains 'router&#45;&gt;old')
        assert ($svg | str contains 'stroke-dasharray')
        assert ($svg | str contains 'Writes &lt;answer&gt; &amp; exits')
        assert ($svg | str contains '+ Added')
        assert ($svg | str contains '#diff-')
        assert ($diagram.html | str contains 'R12')
        let text = open --raw ($diagram.image | path dirname | path join graph.txt)
        assert ($text | str contains '+ router ── calls → new')
        assert ($text | str contains '− router ── calls → old')
        assert equal (open --raw $diagram.image | bytes at 0..<8) 0x[89 50 4e 47 0d 0a 1a 0a]
        let broken = $graph | update visual.edges [{from: entry, relation: calls, to: new, status: added}]
        {head: $head, breakdown: $broken} | to json | save --force $context
        let refused = ^nu --no-config-file $script $url --artifacts --context $context | complete
        assert ($refused.stderr | str contains 'needs a file')
        let stale = ^nu --no-config-file $script $url --expect-head $base --json | complete
        assert ($stale.exit_code != 0)
        assert ($stale.stderr | str contains 'PR head changed')

        let changed = $work | path join changed.json
        $payload | update headRefOid $merge | to json | save $changed
        let refreshed = with-env {REVIEW_FRESH: $changed} {
            ^nu --no-config-file $script $url --artifacts --repo $checkout --context $context | complete
        }
        assert ($refreshed.exit_code != 0)
        assert ($refreshed.stderr | str contains 'PR revisions changed while preparing the review')

        {head: $base, view: $view} | to json | save --force $context
        let rejected = ^nu --no-config-file $script $url --context $context | complete
        assert ($rejected.exit_code != 0)
        assert ($rejected.stderr | str contains 'Review context must match current head')
    }
}
