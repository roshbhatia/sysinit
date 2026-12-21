# Use the same catalog as the launcher, including registered harnesses absent from PATH.
def agent-harnesses [] {
    try {
        ^agents list --all | complete | get stdout | from json --strict | each {|harness|
      {value: $harness.name, description: $harness.label}
    }
    } catch {
        []
    }
}

# Show the agents running in Rex, or launch a named harness.
export extern agents [
  harness?: string@agent-harnesses
  --help(-h)
  ...args: string
]

# List registered harnesses as JSON. A Nushell pipeline receives records.
@structured [] { from json --strict }
export extern "agents list" [
  --all                          # Include unavailable harnesses
  --details                      # Include registry capabilities
  --help(-h)
]

# Inspect harnesses and recent sessions. A Nushell pipeline receives a record.
@structured [--json] { from json --strict }
export extern "agents info" [
  harness?: string@agent-harnesses
  --json                         # Write JSON
  --help(-h)
]

# Open the task board. Pipelines receive the Taskwarrior and queue projection.
@structured [--json] { from json --strict }
export extern "agents board" [
  --context: string
  --project: string
  --repo: string
  --all
  --json
  --help(-h)
  ...terms: string
]

# Rex hosts by label, as agents status and agents new name them.
def agent-hosts [] {
    try {
        [
            local
            ...(^rex --autostart=false hosts list --json | from json | get hosts.host.label)
        ]
    } catch {
        []
    }
}

# List the agents running in Rex on this machine and its hosts.
@structured [--json] { from json --strict }
export extern "agents status" [
  --host: string@agent-hosts     # Read one host
  --repo: string                 # Keep the agents working in this directory
  --saved                        # Include conversations captured on this machine
  --json                         # Write JSON
  --help(-h)
]

# Review the exact conversation and its checkout.
@structured [--json] { from json --strict }
export extern "agents review" [session: string, --json, --help(-h)]

# Focus a running agent's pane and show its session in the Rex app.
export extern "agents attach" [session: string, --help(-h)]

# Reopen a saved conversation in a new Rex tab or session.
export extern "agents resume" [
  session: string
  --session: string              # Open a new Rex session with this name
  --detach                       # Leave the app on the session it shows
  --help(-h)
]

# Prepare or apply a handoff to another harness or host.
@structured [--json] { from json --strict }
export extern "agents handoff" [
  session: string
  --to: string
  --harness: string@agent-harnesses
  --preview
  --apply
  --expect: string
  --json
  --help(-h)
]

# Read the receipts for completed handoffs.
@structured [--json] { from json --strict }
export extern "agents handoffs" [--json, --help(-h)]

# Start a harness in a new Rex tab or session.
export extern "agents new" [
  harness: string@agent-harnesses
  --host: string@agent-hosts     # Start it on a Rex host
  --repo: string                 # Working directory
  --session: string              # Open a new Rex session with this name
  --detach                       # Leave the app on the session it shows
  --help(-h)
]

export extern "agents cloud" [harness: string@agent-harnesses, --session: string, --prompt: string, --environment: string, --preview, --help(-h)]

export extern "agents control" [harness: string@agent-harnesses, action: string, --preview, --allow-host-control, --help(-h)]

# Browse Namespace terminals or pass arguments to Ere's Devbox CLI.
@complete external
export extern "agents devbox" [...args: string]

def thread-output-styles [] {
    [auto plain pretty json ndjson]
}

def thread-search-harnesses [] {
    [
        claude-code
        codex
        copilot
        opencode
        pi
        omp
    ]
}

# List captured threads; piping returns thread records.
@structured [--style json] { from json --strict }
export extern "atuin threads list" [
  --style: string@thread-output-styles
  --help(-h)
]

# Read a captured thread; piping returns its native JSON representation.
@structured [--style json] { from json --strict }
export extern "atuin threads show" [
  thread: string
  --style: string@thread-output-styles
  --help(-h)
]

# Search captured threads; piping returns matching thread records.
@structured [--style json] { from json --strict }
export extern "atuin threads search" [
  ...query: string
  --harness: string@thread-search-harnesses
  --limit: int
  --style: string@thread-output-styles
  --help(-h)
]

@complete external
export extern "agents threads" [--all(-a), --print, --help(-h), ...args: string]

@structured [--style json] { from json --strict }
export extern "agents threads list" [--style: string@thread-output-styles, --help(-h)]

@structured [--style json] { from json --strict }
export extern "agents threads show" [thread: string, --style: string@thread-output-styles, --help(-h)]

@structured [--style json] { from json --strict }
export extern "agents threads search" [
  ...query: string
  --harness: string@thread-search-harnesses
  --limit: int
  --style: string@thread-output-styles
  --help(-h)
]

# Atuin supplies argument completion for these native operations.
export alias "agents threads resume" = atuin threads resume
export alias "agents threads tail" = atuin threads tail
export alias "agents threads import" = atuin threads import
export alias "agents threads enable" = atuin threads enable
