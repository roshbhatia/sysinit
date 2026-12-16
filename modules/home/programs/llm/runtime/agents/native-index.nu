use catalog.nu agent-catalog
use inspect.nu inspect-sessions

# Return metadata on the owning host. A blocked CLI must not hide another index.
export def main [--harness: string, --id: string] {
    let results = agent-catalog | get agents | where {|h| $h.available and $h.sessionProvider? != null and ($harness == null or $h.name == $harness) } | par-each --keep-order {|h|
        let executable = which $h.command | where type == external | first | get path
        let result = try {
            inspect-sessions ($h | insert runtime {executable: $executable}) --all-checkouts --id $id
        } catch {
            {state: failed, sessions: []}
        }
        {name: $h.name, state: $result.state, sessions: $result.sessions}
    }
    {
        schema: 'sysinit.native-sessions/v1'
        sessions: (
            $results
            | each {|r| $r.sessions | where {|s| $id == null or $s.id == $id } | each {|s| $s | insert harness $r.name } }
            | flatten
        )
        errors: ($results | where state != reported | each {|r| $'($r.name) session history: ($r.state)' })
    }
}
