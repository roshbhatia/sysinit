use ./leaf-origin.nu origin-agent

def main [address: string] {
    let prompt = ^cat | str replace --all "\u{1b}[201~" ''
    let expected = $env.SYSINIT_LEAF_ORIGIN | from json --strict
    let pane = ^ty pane context $address | from json --strict
    if $expected == null or (origin-agent $pane.pane) != $expected {
        error make {msg: 'The originating agent session is no longer active in this pane.'}
    }
    let sent = $prompt | ^ty pane send --submit $address | complete
    if $sent.exit_code != 0 {
        error make {
            msg: ($sent.stderr | str trim)
        }
    }
    print $expected.agent
}
