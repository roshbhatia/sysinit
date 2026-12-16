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

# Review sessions or launch a named harness.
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

# Show live agents and optionally focus a pane.
export extern "agents attention" [
  --json                         # Write JSON
  --focus: string                # Focus a live pane by mux address
  --read: string                 # Read an agent pane after checking its owner
  --checkout: string             # Require this checkout in the selected pane
  --harness: string              # Require this harness in the selected pane
  --session-id: string           # Require this native conversation in the selected pane
  --help(-h)
  ...hosts: string
]

# Open the Agent Command Center in the current pane.
export extern "agents center" [
  --origin: string
  --title: string
  --fullscreen
  --host: string                  # Start with sessions from one configured machine
  --help(-h)
]

# Open the task board. Pipelines receive the Taskwarrior and queue projection.
@structured [--json] { from json --strict }
export extern "agents board" [
  --context: string
  --project: string
  --repo: string
  --all
  --workspaces
  --json
  --help(-h)
  ...terms: string
]

# Discover conversations on the selected hosts and in the selected repository.
@structured [--json] { from json --strict }
export extern "agents sessions" [--host: string, --repo: string, --json, --help(-h)]

# Review the exact conversation and its checkout.
@structured [--json] { from json --strict }
export extern "agents review" [session: string, --json, --help(-h)]

# Connect to a running terminal.
export extern "agents attach" [session: string, --help(-h)]

# Resume an exact saved conversation.
export extern "agents resume" [session: string, --help(-h)]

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

# Start a new conversation on a host.
export extern "agents new" [harness: string@agent-harnesses, --host: string, --repo: string, --help(-h)]

export extern "agents cloud" [harness: string@agent-harnesses, --session: string, --prompt: string, --environment: string, --preview, --help(-h)]

export extern "agents control" [harness: string@agent-harnesses, action: string, --preview, --allow-host-control, --help(-h)]

# Choose an installed harness or a captured conversation.
export extern "agents launch" []

# Show the installed session providers and their actions.
@structured [] { from json --strict }
export extern "agents providers" []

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
