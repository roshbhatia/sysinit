use std/assert

const steps = [
    '100'
    '200'
    '300'
    '400'
    '500'
    '600'
    '700'
    '800'
    '900'
]

def scale [hues: record, name: string]: nothing -> record {
    let value = $hues | get $name

    if ($value | describe) == string { scale $hues ($value | str replace '$hue.' '') } else { $value }
}

# A color is a hex literal or a reference that ends at one.
def resolve [base: record, hues: record, value: string]: nothing -> string {
    if $value =~ '^#([0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$' { return $value }

    assert ($value starts-with '$') $'($value) is neither a color nor a reference'

    let path = $value | str substring 1.. | split row '.'
    let target = if ($path | first) == hue {
        scale $hues ($path | get 1) | get ($path | get 2)
    } else {
        $base | get ($path | into cell-path)
    }

    resolve $base $hues $target
}

def leaves [value]: nothing -> list<string> {
    if ($value | describe) == string { return [$value] }

    $value | values | each {|child| leaves $child } | flatten
}

def main [theme_path: path] {
    let theme = open --raw $theme_path | from json --strict
    let base = $theme.base
    let modes = $theme | columns | where {|name| $name in [light dark] }

    assert ($modes | is-not-empty) 'the theme declares no light or dark palette'
    for section in [
        categorical
        text
        background
        border
        scrollbar
        diff
        syntax
        markdown
    ] {
        assert ($section in ($base | columns)) $'the base tree has no ($section)'
    }

    for mode in $modes {
        let hues = $theme | get $mode | get hue

        for name in ([accent interactive neutral] ++ $base.categorical) {
            assert equal (scale $hues $name | columns) $steps $'($mode) hue ($name) is not a full scale'
        }
        for value in (leaves ($base | reject categorical)) {
            resolve $base $hues $value | ignore
        }

        # The terminal shows through the interface, and a dialog covers what is under it.
        assert (resolve $base $hues $base.background.base | str ends-with '00')
        assert equal (resolve $base $hues ($base | get '@dialog' | get background.base) | str length) 7
    }

    print 'OpenCode theme resolves every color, with a clear background and an opaque dialog'
}
