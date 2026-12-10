use std/assert

def main [ty: path, focus: path, probe: path] {
    let catalog = ^$ty shortcuts | from json --strict
    assert equal $catalog.version 'sysinit.ty/v1'
    let ids = $catalog.shortcuts | each {|shortcut| [$shortcut.provider $shortcut.name] }
    for id in [
        [leaf open]
        [leaf pr]
        [leaf plan]
        [leaf review]
        [leaf branch]
        [review pr]
        [tui open]
        [nvim review]
        [nvim last-turn]
        [shell run]
        [ere arrakis]
        [agents center]
    ] {
        assert ($id in $ids) $"Missing shortcut ($id)"
    }

    let bin = mktemp --directory | path expand --strict
    for command in [
        leaf-pane
        pr-review
        terminal-ui-present
        agent-diff
        ty
        ere
    ] {
        let fixture = $bin | path join $command
        "#!/bin/sh\nprintf '%s\\n' \"$@\"\nexit \"${SHORTCUT_EXIT_CODE:-0}\"\n" | save $fixture
        chmod +x $fixture
    }

    with-env {PATH: ($env.PATH | prepend $bin)} {
        let plan = '/tmp/a plan $(literal).md'
        assert equal (^$ty shortcut leaf open --pane=42 -- $plan | lines) [open --pane=42 -- $plan]
        assert equal (^$ty shortcut leaf pr --pane=42 -- 123 | lines) [pr --pane=42 -- "123"]
        let pr_url = 'https://github.com/example/another-repo/pull/123'
        assert equal (^$ty shortcut review pr --pane=42 -- $pr_url --context $plan | lines) [
            --beside --pane=42 $pr_url --context $plan
        ]
        assert equal (^$ty shortcut tui open --pane=42 -- '/tmp/view spec.json' | lines) [--pane=42 -- '/tmp/view spec.json']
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
        let context = {address: '42', cwd: $bin, fullscreen: true} | to json --raw | encode hex
        assert equal (^$ty shortcut agents center --context $context | lines) [
            pane center '42' --cwd $bin --fullscreen
        ]
        assert equal (^$ty shortcut nvim review --context $context --background | lines) [
            --json --pane-id '42' --cwd $bin --fullscreen --background
        ]
        assert equal (^$ty shortcut shell run --context $context -- echo $cwd | lines) [
            pane run '42' --cwd $bin -- echo $cwd
        ]

        let ere_binary = $bin | path join ere
        assert equal (^$ty shortcut ere arrakis --context $context | lines) [
            pane run '42' --cwd $bin -- $ere_binary --host arrakis start
        ]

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

    with-env {HOME: $bin} {
        let address = $'pane:(("a" | fill --character "a" --width 64)):42'
        let result = ^$ty pane present arrakis $address 'arrakis workspace' | from json --strict
        assert equal $result.address $address
        let request = $bin | path join .local state wezterm focus-request.json
        ^lua $probe $focus $request $address
        assert not ($request | path exists)
    }
}
