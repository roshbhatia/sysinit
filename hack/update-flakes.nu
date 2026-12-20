def github [endpoint: string] {
    let result = ^gh api $endpoint | complete

    if $result.exit_code != 0 { error make {msg: $result.stderr} }

    $result.stdout | from json
}

def latest-tag [current: string, tags: list<string>] {
    $tags | prepend $current | enumerate | each {|entry|
        let version = $entry.item | str replace --regex '^v' '' | split row '.' | each { into int }
        {tag: $entry.item, major: $version.0, minor: $version.1, patch: $version.2, order: (0 - $entry.index)}
    } | sort-by major minor patch order | last | get tag
}

def main [--root: path, --group: string = all] {
    if $group not-in [all core sources] { error make {msg: 'group must be all, core, or sources'} }

    let root = $root | default ($env.FILE_PWD | path dirname) | path expand --strict
    let tracked = ^git -C $root ls-files -- flake.nix '*/flake.nix' | complete

    if $tracked.exit_code != 0 { error make {msg: $tracked.stderr} }

    let paths = $tracked.stdout | lines | each {|path| {path: $path, depth: ($path | split row '/' | length)}} | sort-by depth path
    let core = [
        nixpkgs
        darwin
        determinate
        home-manager
        flake-parts
        systems
        stylix
        onepassword-shell-plugins
        nur
        nix-gaming
        comin
        swayfx
        scenefx
        rust-overlay
        pyproject-nix
        uv2nix
        pyproject-build-systems
    ]

    mut cache = {}

    for relative in $paths.path {
        if $group == sources and $relative != 'flake.nix' { continue }

        let path = $root | path join $relative
        if $relative != 'flake.nix' {
            let lock = $relative | path dirname | path join flake.lock
            let tracked_lock = ^git -C $root ls-files -- $lock | complete

            if $tracked_lock.exit_code != 0 { error make {msg: $tracked_lock.stderr} }
            if ($tracked_lock.stdout | is-empty) or not ($root | path join $lock | path exists) { continue }
        }
        let selective = $group != all and $relative == 'flake.nix'
        let selected = if $selective {
            let lock = open --raw ($root | path join flake.lock) | from json

            $lock.nodes | get $lock.root | get inputs | transpose name node | where {|input|
                $input.name != 'tailscale-nixpkgs' and (($input.name in $core) == ($group == core))
            } | each {|input| $input | insert original ($lock.nodes | get $input.node | get original) }
        } else {
            []
        }
        if $selective and ($selected | is-empty) { continue }

        mut text = open --raw $path

        let references = $text | parse --regex 'github:(?P<owner>[^/"?]+)/(?P<repository>[^/"?]+)/(?P<reference>[^"?]+)(?P<query>\?[^"\s]*)?'

        for reference in $references {
            let pinned = $reference.reference
            if $selective and not ($selected | any {|input|
                let original = $input.original

                $original.owner? == $reference.owner and $original.repo? == $reference.repository and ($original.rev? | default $original.ref?) == $pinned
            }) { continue }

            let kind = if $pinned =~ '^[0-9a-f]{40}$' { 'sha' } else if $pinned =~ '^v?\d+\.\d+\.\d+$' { 'tag' } else { continue }

            let repository = $'($reference.owner)/($reference.repository)'
            let key = $'($repository):($kind)'

            if $key not-in $cache {
                let replacement = if $kind == sha {
                    let branch = if $repository == NixOS/nixpkgs {
                        'nixpkgs-unstable'
                    } else {
                        github $'repos/($repository)' | get default_branch
                    }

                    github $'repos/($repository)/commits/($branch)' | get sha
                } else {
                    let releases = github $'repos/($repository)/releases?per_page=100'

                    mut tags = $releases | where {|release| not $release.draft and not $release.prerelease} | get tag_name | where {|tag| $tag =~ '^v?\d+\.\d+\.\d+$'}

                    if ($tags | is-empty) {
                        $tags = github $'repos/($repository)/tags?per_page=100' | get name | where {|tag| $tag =~ '^v?\d+\.\d+\.\d+$'}
                    }

                    latest-tag $pinned $tags
                }

                $cache = $cache | upsert $key $replacement
            }

            let candidate = $cache | get $key
            if $kind == sha and $candidate != $pinned {
                let comparison = github $'repos/($repository)/compare/($pinned)...($candidate)?per_page=1'
                if $comparison.status != ahead {
                    print --stderr $'Keeping ($repository) at ($pinned): default branch is ($comparison.status).'
                    continue
                }
            }
            let query = $reference.query? | default ''

            $text = $text | str replace --all $'github:($repository)/($pinned)($query)"' $'github:($repository)/($candidate)($query)"'
        }

        $text | save --force $path

        cd ($path | path dirname)

        let updated = ^nix flake update ...($selected | get -o name | default []) | complete

        print --no-newline $updated.stdout
        print --stderr --no-newline $updated.stderr

        if $updated.exit_code != 0 { exit $updated.exit_code }
    }
}
