use ../lib/carapace.nu
use ../lib/process.nu [checked-command with-fixture]
use std/assert

const schema_check = path self opencode-schema.nu
const theme_check = path self opencode-theme.nu

def main [manifest: path] {
    let fixture = open $manifest
    let tui = open --raw $fixture.tui | from json --strict

    assert equal $tui.keybinds."diff.open" '<leader>d'
    assert equal ($tui.diffs | select source single tree) {source: turn, single: true, tree: true}

    # A plugin loads from where it is installed: the CLI takes a directory, the server a file.
    for configuration in [
        $tui
        (open --raw $fixture.main | from json --strict)
    ] {
        assert ('plugins' not-in ($configuration | columns))
    }
    let installed = $fixture.installed | where {|path| $path starts-with 'opencode/plugins/' }
    assert ($installed | is-not-empty)
    for path in $installed {
        assert ($path =~ '^opencode/plugins/[^/]+(\.js|/tui\.(js|tsx))$') $'($path) is not a loadable plugin path'
    }

    checked-command $nu.current-exe --no-config-file $schema_check $fixture.schemas $fixture.main $fixture.tui | ignore

    # Without a palette the terminal's own colors theme the interface.
    assert equal $tui.theme.name 'system'
    assert equal $fixture.themed.name 'sysinit'
    checked-command $nu.current-exe --no-config-file $theme_check $fixture.themed.theme | ignore

    with-fixture {|root|
        let plugins = $root | path join opencode
        let configuration = $root | path join .config

        mkdir ($plugins | path join plugins)
        cp $fixture.review ($plugins | path join plugins sysinit-review.tsx)
        cp $fixture.process ($plugins | path join sysinit-process.ts)
        cp $fixture.edits ($plugins | path join plugins sysinit-edits.ts)
        cp $fixture.probe ($root | path join opencode-plugins.test.js)

        checked-command ln -s ../sysinit-process.ts ($plugins | path join plugins sysinit-process.ts) | ignore
        carapace install $configuration $fixture.bridge {
            'opencode.yaml': $fixture.specification
            'opencode2.yaml': $fixture.alias
        }

        with-env {HOME: $root, XDG_CONFIG_HOME: $configuration, OPENCODE_PLUGIN_DIR: $plugins} {
            do {
                cd $root
                checked-command bun test ./opencode-plugins.test.js | print
            }

            for command in [opencode opencode2] {
                carapace check-completion $command [run --sta] '--standalone'
            }
        }
    }
}
