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

A head-bound breakdown can include `enrichments` with any of `goal`, `change`,
`why`, or `impact`. Use `visual` for a decision whose outcomes a reviewer can
verify. The diagram is rendered as a PNG beside the walkthrough in WezTerm
and as a linked SVG in the browser. A CI projection also displays its PNG.

```json
{
  "visual": {
    "title": "Resolve requested version",
    "branches": [
      {"when": "Stable release matches", "then": "Install stable", "file": "src/resolve.ts", "line": 42},
      {"when": "Only alpha matches", "then": "Try the opt-in fallback", "file": "src/resolve.ts", "line": 55, "changed": true}
    ]
  },
  "enrichments": {"impact": "Existing callers keep stable-first resolution."}
}
```

Use a changed file and a right-side diff line for each branch. Press its number
(1–9) to open that hunk in Hunk. In Files, focus the table with Tab, choose a
file with the arrow keys and press `d` to inspect its patch. Press `v` for the
full PR in Neovim Diffview. Outside WezTerm the shortcuts use the browser.

For screenshots or other generated visuals, supply `visual.image` as a local
PNG path relative to the context file, with a descriptive `title`. Optional
branches provide the same evidence shortcuts beside the image.
