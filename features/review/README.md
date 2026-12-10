# Pull request review

```sh
pr-review 123
pr-review 123 --repo /path/to/checkout
pr-review /path/to/checkout --tui
pr-review https://github.com/OWNER/REPO/pull/123 --projection ci
ty shortcut review pr -- https://github.com/OWNER/REPO/pull/123
```

A GitHub.com PR URL works from any directory, including copied links to the
Files or Commits tab. A checkout path selects the PR for its current branch.
With a PR number, the CLI uses the current checkout or the one given by
`--repo`. GitHub CLI authentication supplies access to private repositories.

`--projection ci` compares a changed GitHub Actions workflow against the PR merge base with GitHub Next Projections. If several workflows changed, select the relevant one with `--workflow PATH`. It generates a
comparison JSON file, standalone HTML, and a PNG when a compatible browser
can render it. The interactive CLI displays the graph in the current terminal. Set `PROJECTIONS_BROWSER` to a browser
executable if automatic detection fails.

## Agent context

Collect evidence with `pr-review TARGET --json`, inspect the matching diff,
and save a private context file with the reviewed `head` and a `breakdown`.

```json
{
  "head": "<head from pr-review --json>",
  "breakdown": {
    "summary": "Retries reuse the request ID from the first attempt.",
    "steps": [
      {
        "title": "Read the retry handler",
        "body": "Follow the request ID from retries.ts into the storage write."
      }
    ]
  }
}
```

Run `pr-review TARGET --context FILE` or
`ty shortcut review pr -- TARGET --context FILE`. Use the arrow keys to
switch sections and press Enter to read the full breakdown in the terminal pager. The breakdown can also contain `findings` with the same
`{title, body}` shape as `steps`. Add a `view` from the
`terminal-ui catalog` to supply a custom terminal layout. The CLI populates
`state.review` with fresh data and rejects the context if the head changed.
Use `--expect-head SHA` when fetching evidence for a specific revision.

The graph image shows entities and directed relationships. Use the same label for
the same entity, and qualify ambiguous symbols. Numbered links open the
evidence for each edge. Unmarked edges give the surrounding context.

```json
{
  "visual": {
    "title": "Where the resolver falls back",
    "nodes": {"findAlpha": {"status": "added", "detail": "Returns a matching alpha release."}},
    "edges": [
      {"from": "install", "relation": "calls", "to": "resolve"},
      {"from": "resolve", "relation": "tries after a stable miss", "to": "findAlpha", "status": "added", "file": "src/resolve.ts", "line": 55}
    ]
  },
  "enrichments": {"impact": "Existing callers keep stable-first resolution."}
}
```

Mark changes with `added` or `removed` and provide the changed file. Supply a
head-side diff line when available. A removed edge can link to its file. A
supplied `visual.image` PNG and older `visual.branches` contexts also work.

`pr-review TARGET --context FILE` uses the current terminal. WezTerm displays
the whole graph and redraws it on resize. Press h, j, k, or l to zoom toward the
left, bottom, top, or right. Keep using those keys or the arrows to pan. Press z
to toggle between a centered detail and the whole graph, or 0 to fit. In a
text-only terminal the same directions scroll the edge list.

Press Enter to open the walkthrough. Use h/l to change tabs and j/k to select
a file or scroll the current section. You can move straight from changing a tab
to selecting a file. Press q to quit. Enter reads the complete breakdown in
the pager, g returns to the graph, 1–9 open linked hunks, d opens the selected
file in Hunk, and v opens the PR in Neovim Diffview. Quitting a diff returns to
the walkthrough in the same terminal. Press b on the graph or in the walkthrough
to browse that projection explicitly, or run `pr-review TARGET --projection ci
--browser`. On macOS this runs Leaf Browser in the terminal. In the CI viewer, **Fit to view** sits between the zoom buttons. Ctrl+Q returns to the review. On graphical Linux
it uses the desktop browser; a headless host prints the exported file path.

From an agent use `ty shortcut review pr -- TARGET --context FILE` to open a
dedicated review tab in the originating window. The origin keeps its layout.
For scripts, `--json` prints evidence and `--artifacts` prints paths to the
graph, terminal spec, text breakdown, and HTML export.
