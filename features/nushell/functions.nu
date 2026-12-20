# Ported from the zsh tree so a nushell pane keeps the same command surface.

def sysinit-ls-icon [kind: string] {
    match $kind {
        dir => (char --integer 0xf07b)
        symlink => (char --integer 0xf0c1)
        socket => (char --integer 0xf6a7)
        pipe => (char --integer 0xf569)
        _ => (char --integer 0xf15b)
    }
}

export def ls [
    --all(-a)
    --long(-l)
    --short-names(-s)
    --full-paths(-f)
    --du(-d)
    --directory(-D)
    --mime-type(-m)
    --threads(-t)
    ...pattern: glob
]: nothing -> table {
    let pattern = if ($pattern | is-empty) { [.] } else { $pattern }

    (%ls
    --all=$all
    --long=$long
    --short-names=$short_names
    --full-paths=$full_paths
    --du=$du
    --directory=$directory
    --mime-type=$mime_type
    --threads=$threads
    ...$pattern
  )
    | insert icon {|row| sysinit-ls-icon $row.type }
    | move icon --before name
}

export alias ll = ls --all --long

export def "pr urls" [--refresh(-f)]: string -> list<string> {
    let message = $in

    if ($message | str trim | is-empty) { return [] }

    let present = ($message
        | parse --regex '(?i)(?:https?://)?github\.com/(?P<owner>[a-z0-9-]+)/(?P<repo>[a-z0-9_.-]+)/pull/(?P<number>[1-9][0-9]*)(?:[/?#\s<>|),.;]|$)'
        | each {|pr| $"https://github.com/($pr.owner)/($pr.repo)/pull/($pr.number)" })

    let cache_root = (
        $env.XDG_CACHE_HOME?
        | default ($nu.home-dir | path join ".cache")
        | path join "gh-dash" "prq-v1"
    )
    let cache_file = $cache_root | path join $"($message | hash sha256).json"

    if not $refresh {
        let cached = try {
            open --raw $cache_file | from json
        } catch {
            null
        }

        if $cached != null and $cached == ($present | uniq) { return $cached }
    }

    let result = (
        $message
        | ^ask --quiet --schema 'urls:[]string' -- 'Extract GitHub pull request URLs from stdin. Return {"urls": ["https://github.com/owner/repo/pull/123"]}. Accept Slack link markup and links without a scheme. Remove suffix paths, queries, and fragments. Preserve owner/repository spelling, preserve order, and deduplicate. Include only PR links explicitly present in the input; return an empty list when none exist.'
        | complete
    )

    if $result.exit_code != 0 {
        error make {msg: $"ask failed: ($result.stderr | str trim)"}
    }

    let urls = $result.stdout | from json | get urls

    for url in $urls {
        if ($url | describe) != 'string' or ($url not-in $present) {
            error make {msg: $"ask returned a PR URL not present in the input: ($url)"}
        }
    }

    let ordered = $urls | uniq

    if $ordered != ($present | uniq) {
        error make {msg: "ask omitted or reordered PR URLs; no PRs were opened"}
    }

    try {
        mkdir $cache_root

        ^chmod 700 $cache_root

        let temporary = $cache_root | path join $"(random uuid).tmp"

        $ordered | to json --raw | save --force $temporary

        ^chmod 600 $temporary

        mv --force $temporary $cache_file
    } catch {
        print -e "prq: could not cache the validated PR list"
    }

    $ordered
}

export def prq [--dry-run, --refresh(-f)] {
    let piped = $in

    let message = if ($piped | is-empty) {
        let clipboard = (^pbpaste | complete)

        if $clipboard.exit_code != 0 {
            error make {msg: $"Could not read clipboard: ($clipboard.stderr | str trim)"}
        }

        $clipboard.stdout
    } else {
        $piped
    }

    let urls = $message | pr urls --refresh=$refresh

    if $dry_run { return $urls }

    for url in $urls {
        print -e $"Opening ($url); quit gh-dash to continue to the next PR."

        ^gh dash $url

        if $env.LAST_EXIT_CODE != 0 { error make {msg: $"gh dash failed for ($url)"} }
    }
}

export def "path.print" [] {
    $env.PATH | to text | ^bat --style=numbers,grid --language=txt
}

export def "env.print" [pattern?: string] {
    let prefix = $pattern | default ""

    $env
    | transpose name value
    | where {|row| $row.name | str starts-with $prefix }
    | sort-by name
    | each {|row| $"($row.name)=($row.value | into string)" }
    | to text
    | ^bat --style=numbers,grid --language=txt
}

export alias nuvim-plugin-context = nuvim context

export alias nuvim-plugin-servers = nuvim servers

export def --env nuvim [] {
    if ($env.NVIM? | default "" | is-not-empty) {
        return (nuvim-plugin-context)
    }

    let servers = (nuvim-plugin-servers)

    if ($servers | is-empty) {
        error make {msg: "nuvim: no running Neovim sessions found"}
    }

    let selected = if ($servers | length) == 1 {
        $servers | first
    } else {
        $servers
        | input list --display {|server| $"($server.label)  ($server.cwd)  pid ($server.pid)"} "Choose a Neovim session:"
    }

    $env.NVIM = $selected.server

    nuvim-plugin-context
}

export-env {

    # `pre_execution` only marks work, so interactive readers never race a terminal capture.
    $env.config.hooks.pre_execution = (
  $env.config.hooks.pre_execution?
  | default []
  | append {||
    if ($env.ASK_CAPTURE? | default "1") == "1" and ($env.REX_BLOCK? | is-not-empty) {
      $env.ASK_CAPTURE_ID = $env.REX_BLOCK
      $env.ASK_CAPTURE_PENDING = "1"
    }
  }
)

    $env.config.hooks.pre_prompt = (
  $env.config.hooks.pre_prompt?
  | default []
  | append {||
    if ($env.ASK_CAPTURE? | default "1") == "1" and ($env.REX_BLOCK? | is-not-empty) {
      $env.ASK_CAPTURE_ID = $env.REX_BLOCK
      let initialized = ($env.ASK_CAPTURE_INITIALIZED? | default "0") == "1"
      let command_finished = ($env.ASK_CAPTURE_PENDING? | default "0") == "1"

      if (
        (not $initialized or $command_finished)
        and (which ask | is-not-empty)
        and (which rex | is-not-empty)
      ) {
        do --ignore-errors {
          let snapshot = (
            ^@timeout@ 0.25 rex --autostart=false capture --block $env.REX_BLOCK
            | complete
          )
          if $snapshot.exit_code == 0 {
            $snapshot.stdout | ^ask --capture
          }
        }
      }

      $env.ASK_CAPTURE_INITIALIZED = "1"
    }

    hide-env --ignore-errors ASK_CAPTURE_PENDING
  }
)
}
