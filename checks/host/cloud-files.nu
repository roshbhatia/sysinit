use std/assert

def main [
    committed: path
    rendered: path
    script: path
    environment: path
    installer_host: string
] {
    assert equal (open --raw $committed) (open --raw $rendered) 'Cloud setup drifted; run hack/generate-cloud.sh'

    let contacted = open --raw $script
    | split row 'https://'
    | skip 1
    | each {|value| $value | parse --regex '^(?<host>[A-Za-z0-9.-]+)' }
    | flatten
    | get host
    | uniq

    let allowed = open $environment | get egressAllowlist
    let missing = $contacted | where {|host| $host not-in $allowed }

    assert ($missing | is-empty) $'Cloud setup contacts hosts missing from its allowlist: ($missing)'
    assert ($installer_host in $contacted) 'URL extraction omitted the installer host'

    with-env {SYSINIT_REVISION: ''} {
        for args in [[] ['stable'] ['0123456789abcdef0123456789abcdef01234567' 'unexpected']] {
            let rejected = ^bash $script ...$args | complete
            assert equal $rejected.exit_code 2
            assert ($rejected.stderr | str contains 'usage:')
        }
    }

    let repository = ^mktemp -d | str trim
    ^git -C $repository init --quiet --initial-branch=stable
    ^git -C $repository -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet --allow-empty -m stable
    with-env {
        GIT_CONFIG_COUNT: '1'
        GIT_CONFIG_KEY_0: $'url.file://($repository).insteadOf'
        GIT_CONFIG_VALUE_0: 'https://github.com/roshbhatia/sysinit.git'
    } {
        let rejected = ^bash $script ('0' | fill --width 40 --character '0') | complete
        assert equal $rejected.exit_code 2
        assert ($rejected.stderr | str contains 'does not match the verified Sysinit stable commit')
    }
}
