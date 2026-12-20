use std/assert

# Rex judges the files that Nix installs in place of `rex skill setup`.
def main [manifest: path, rex: path] {
    let home = $env.TMPDIR | path join home

    for file in (
        open --raw $manifest
        | from json
        | get files
        | transpose path source
    ) {
        let target = $home | path join $file.path

        mkdir ($target | path dirname)
        cp $file.source $target
    }

    let status = with-env {HOME: $home} {
        ^$rex --autostart=false skill status --json | from json
    }

    assert equal ($status.harnesses | get id | sort) [claude codex opencode pi]

    for harness in $status.harnesses {
        for item in $harness.items {
            let expected = if $item.kind == hook and $harness.id in [opencode pi] {
                'unsupported'
            } else {
                'current'
            }

            assert equal $item.state $expected $'($harness.id) ($item.kind)'
        }
    }

    print 'Rex reports its skill and session hooks as current'
}
