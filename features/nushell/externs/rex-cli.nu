# Completions for the rex CLI through its own `rex __complete` command, bound
# to this one command instead of the single global external completer.
# From the Nushell core team gist ayax79/7e7569fe473fda1c65e677466c89c097.
def "nu-complete rex debug" [message: string] {
    let file = $env.BASH_COMP_DEBUG_FILE? | default ""
    if $file != "" {
        $"($message)\n" | save --append $file
    }
}

def "nu-complete rex" [place: record] {
    let ShellCompDirectiveError = 1
    let ShellCompDirectiveNoSpace = 2
    let ShellCompDirectiveNoFileComp = 4
    let ShellCompDirectiveFilterFileExt = 8
    let ShellCompDirectiveFilterDirs = 16
    let ShellCompDirectiveKeepOrder = 32

    # $place.command holds the words of the command line, with aliases already
    # expanded, and ends with "" when the cursor is on an empty argument. This
    # is exactly what the __complete command expects after the program name.
    let args = $place.command | skip 1
    if ($args | is-empty) {
        return {
            completions: []
            fallback: true
        }
    }
    let current = $args | last

    nu-complete rex debug "========= starting completion logic =========="
    nu-complete rex debug $"Calling: rex __complete ($args | to nuon)"

    # Active help is not supported by nushell.
    let result = try {
        with-env {REX_ACTIVE_HELP: "0"} { run-external "rex" "__complete" ...$args | complete }
    } catch {
        null
    }
    if $result == null or $result.exit_code != 0 {
        nu-complete rex debug "Completion command failed; falling back to file completion"
        return {
            completions: []
            fallback: true
        }
    }

    # The last line of the output is the directive, as ":<number>".
    let lines = $result.stdout | lines
    if ($lines | is-empty) or not (($lines | last) =~ '^:\d+$') {
        nu-complete rex debug "No directive found; falling back to file completion"
        return {
            completions: []
            fallback: true
        }
    }
    let directive = $lines | last | str substring 1.. | into int
    let candidates = $lines | drop | where {|line| $line != "" and not ($line | str starts-with "_activeHelp_ ") }
    nu-complete rex debug $"Directive: ($directive), candidates: ($candidates | length)"

    if ($directive bit-and $ShellCompDirectiveError) != 0 {
        return {
            completions: []
        }
    }

    # With the --flag=value form, complete the value and keep the flag in front of it.
    let flag_form = $current | parse --regex '^(?<flag>-[^=]+=)(?<value>.*)$'
    let flag_prefix = if ($flag_form | is-empty) { "" } else { $flag_form.0.flag }
    let to_complete = if ($flag_form | is-empty) { $current } else { $flag_form.0.value }

    let filter_ext = ($directive bit-and $ShellCompDirectiveFilterFileExt) != 0
    let filter_dirs = ($directive bit-and $ShellCompDirectiveFilterDirs) != 0
    if $filter_ext or $filter_dirs {
        # The candidates are file extensions, or at most one directory to complete in.
        let values = $candidates | each {|line| $line | split row "\t" | first }
        let paths = if $filter_ext {
            $to_complete
            | commandline complete --type path --detailed
            | where {|path| $path.kind? == "directory" or ($values | any {|ext| $path.value | str ends-with $".($ext)" }) }
        } else if ($values | is-empty) {
            $to_complete | commandline complete --type directory --detailed
        } else {
            let base = $values | first | str trim --right --char "/"
            $"($base)/($to_complete)"
            | commandline complete --type directory --detailed
            | each {|path| $path | update value ($path.value | str replace $"($base)/" "") }
        }
        # Keep nushell's own suggestion fields so these behave like its file completion.
        return {
            completions: ($paths | each {|path|
                $path | reject --optional span type | update value $"($flag_prefix)($path.value)"
            })
            options: {filter: false}
        }
    }

    let completions = $candidates | each {|line|
        let parts = $line | split row "\t"
        let description = $parts | skip 1 | str join "\t" | str trim
        if $description == "" {
            {value: ($parts | first)}
        } else {
            {value: ($parts | first), description: $description}
        }
    }

    # Keep the completions that start with what was typed. When there are none,
    # keep the ones that contain it.
    let prefixed = $completions | where {|it| $it.value | str starts-with $to_complete }
    let completions = if ($prefixed | is-empty) {
        $completions | where {|it| $it.value | str contains $to_complete }
    } else {
        $prefixed
    }

    if ($completions | is-empty) {
        if ($directive bit-and $ShellCompDirectiveNoFileComp) != 0 {
            return {
                completions: []
            }
        }
        return {
            completions: []
            fallback: true
        }
    }

    # nushell only sorts the completions it filters, so sort them here.
    let completions = if ($directive bit-and $ShellCompDirectiveKeepOrder) == 0 {
        $completions | sort-by value
    } else {
        $completions
    }

    let space = ($directive bit-and $ShellCompDirectiveNoSpace) == 0
    {
        completions: ($completions | each {|it|
            $it | update value $"($flag_prefix)($it.value)" | insert append_whitespace $space
        })
        # The script does its own filtering and sorting. The completions depend
        # on state outside nushell, so they must not be cached.
        options: {filter: false, sort: false, cache: false}
    }
}

@complete "nu-complete rex"
export extern rex [...args]
