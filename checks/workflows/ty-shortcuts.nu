use std/assert

def main [ty: path] {
    let catalog = ^$ty shortcuts | from json --strict
    assert equal $catalog.version 'sysinit.ty/v1'
    let ids = $catalog.shortcuts | each {|shortcut| [$shortcut.provider $shortcut.name] }
    for id in [
        [leaf plan]
        [leaf review]
        [leaf branch]
        [nvim review]
        [nvim last-turn]
        [shell run]
    ] {
        assert ($id in $ids) $"Missing shortcut ($id)"
    }

    let bin = mktemp --directory
    for command in [leaf-pane agent-diff ty] {
        let fixture = $bin | path join $command
        "#!/bin/sh\nprintf '%s\\n' \"$@\"\nexit \"${SHORTCUT_EXIT_CODE:-0}\"\n" | save $fixture
        chmod +x $fixture
    }

    with-env {PATH: ($env.PATH | prepend $bin)} {
        let plan = '/tmp/a plan $(literal).md'
        let result = ^$ty shortcut leaf plan --pane=42 -- $plan | lines
        assert equal $result [plan --pane=42 -- $plan]

        let cwd = '/tmp/a checkout'
        let result = ^$ty shortcut leaf review --cwd $cwd -- --staged | lines
        assert equal $result [review --cwd $cwd -- --staged]

        let result = ^$ty shortcut nvim review --pane-id=42 --background | lines
        assert equal $result [--json --pane-id=42 --background]

        assert equal (^$ty shortcut nvim last-turn | lines) [--json --last-turn]
        assert equal (^$ty shortcut leaf branch --pane=42 | lines) [branch --pane=42]
        assert equal (^$ty shortcut shell run -- echo $cwd | lines) [pane run -- echo $cwd]

        let failed = with-env {SHORTCUT_EXIT_CODE: '17'} {
            ^$ty shortcut leaf review | complete
        }
        assert equal $failed.exit_code 17
    }

    let missing = ^$ty shortcut leaf missing | complete
    assert equal $missing.exit_code 2
    assert ($missing.stderr | str contains 'See ty shortcuts')
    let incomplete = ^$ty shortcut leaf | complete
    assert equal $incomplete.exit_code 2
}
