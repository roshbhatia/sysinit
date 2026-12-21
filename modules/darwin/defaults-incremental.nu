# A tile's path, or null for a spacer. The Dock stores it as a file URL.
def tile-path [tile: record] {
    let url = $tile | get -o tile-data.file-data._CFURLString

    if $url == null { return null }

    $url | url decode | str replace --regex '^file://' '' | str trim --right --char '/'
}

# The Dock adds a GUID, a bookmark and a label to each tile it reads, so a tile
# is identified by its type and path alone.
def dock-tiles [tiles: list<any>] {
    $tiles | each {|tile|
        {type: ($tile | get -o tile-type | default file-tile), path: (tile-path $tile)}
    }
}

export def apply [entries: list<any>, --defaults: string = '/usr/bin/defaults', --restart: string = '/usr/bin/killall'] {
    let domains = ($entries | reduce --fold {} {|entry, domains|
    let domain = if ($entry.0 | str starts-with '~') { $entry.0 | path expand } else { $entry.0 }
    let previous = $domains | get -o $domain | default {}
    $domains | upsert $domain ($previous | merge $entry.1)
  })

    mut changed = 0

    mut dock_changed = false

    for domain in ($domains | columns) {
        let exported = (^$defaults export $domain - | complete)

        let current = if $exported.exit_code == 0 {
            $exported.stdout | from plist
        } else if ($exported.stderr + $exported.stdout | str contains 'does not exist') {
            {}
        } else {
            error make {msg: $exported.stderr}
        }

        let desired = $domains | get $domain

        for key in ($desired | columns) {
            let exists = $key in ($current | columns)
            let tiles = $domain == 'com.apple.dock' and $key in [persistent-apps persistent-others] and ($desired | get $key) != null

            # A tile for an app that this activation has yet to install would show
            # as a question mark, so it waits for the activation that finds the app.
            let value = if $tiles {
                $desired | get $key | where {|tile|
                    let path = tile-path $tile

                    $path == null or ($path | path exists)
                }
            } else {
                $desired | get $key
            }

            let same = if $tiles and $exists {
                (dock-tiles ($current | get $key)) == (dock-tiles $value)
            } else {
                $exists and ($current | get $key) == $value
            }

            if $same { continue }

            let result = if $value == null {
                if not $exists { continue }

                ^$defaults delete $domain $key | complete
            } else {
                let payload = $value | to plist

                ^$defaults write $domain $key $payload | complete
            }

            if $result.exit_code != 0 { error make {msg: $result.stderr} }

            $changed += 1

            $dock_changed = $dock_changed or $domain == 'com.apple.dock'
        }
    }

    if $dock_changed {
        ^$restart -q Dock | complete | ignore
    }

    print $"sysinit: updated ($changed) macOS defaults"

    $changed
}

def main [inventory: path] {
    apply (open --raw $inventory | from json) | ignore
}
