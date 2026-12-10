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
can render it. Open the HTML in a browser or display a PNG in WezTerm with
`wezterm imgcat /path/to/ci.png`. Set `PROJECTIONS_BROWSER` to a browser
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
switch sections and press Enter to open the full HTML breakdown in the
default browser. The breakdown can also contain `findings` with the same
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

`pr-review TARGET --context FILE --open` opens the HTML breakdown in the default
browser. Use `--artifacts` to print a JSON record containing the breakdown,
terminal spec, optional graph image and working directory. Either runs from a
shell or agent without a terminal multiplexer.

`ty shortcut review pr -- TARGET --context FILE` opens one pane below the
caller. A graph gets the whole pane. Enter opens the breakdown, t opens the
interactive walkthrough, and q closes the preview. Without an image the
shortcut opens the walkthrough directly. In the walkthrough, number keys 1–9
open linked hunks, d opens a selected file patch, and v opens the PR diff.
The shortcut uses Hunk and Neovim Diffview. The standalone TUI opens links
in the default browser.
