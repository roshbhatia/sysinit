use std/assert

# Runs `email sync` against a fixture maildir with mbsync stubbed, so local
# edits and simulated server changes exercise the tag and folder mapping.
def main [source: path] {
    let root = mktemp --directory
    let mail = $root | path join Mail
    let account = $mail | path join personal
    let tool = {|name|
        which --all $name | where type == external | get path.0
    }

    $env.NOTMUCH_CONFIG = $root | path join notmuch-config
    [
        "[database]"
        $"path=($mail)"
        "[user]"
        "name=Test"
        "primary_email=test@example.com"
        "[new]"
        "tags=new"
        "ignore=.mbsyncstate;.mbsyncstate.journal;.mbsyncstate.new;.mbsyncstate.lock;.uidvalidity"
        "[search]"
        "exclude_tags=spam;trash;"
        "[maildir]"
        "synchronize_flags=true"
    ] | str join "\n" | save $env.NOTMUCH_CONFIG
    [
        {name: personal, address: test@example.com, path: $account}
    ] | to json | save ($root | path join accounts.json)

    let substitutions = {
        accounts: ($root | path join accounts.json)
        config: $env.NOTMUCH_CONFIG
        state: ($root | path join state account)
        state_dir: ($root | path join state)
        notmuch: (do $tool "notmuch")
        emacs: (do $tool "true")
        init: ""
        mbsync: (do $tool "true")
        msmtp: (do $tool "echo")
        mkdir: (do $tool "mkdir")
        chmod: (do $tool "chmod")
        platform: linux
        secret_tool: (do $tool "echo")
    }
    let client = write-client $root email $source $substitutions
    let signed_out = (write-client
        $root
        email-signed-out
        $source
        ($substitutions | update secret_tool (do $tool "false"))
    )

    let fixture = [
        [id, folders, flags];
        [one, [INBOX "[Gmail]/All Mail"], S]
        [two, ["[Gmail]/All Mail" Work], S]
        [three, ["[Gmail]/All Mail" "[Gmail]/Sent Mail"], S]
        [four, [INBOX "[Gmail]/All Mail"], ""]
    ]
    for message in $fixture {
        for folder in $message.folders {
            let directory = $account | path join $folder
            for sub in [cur new tmp] { mkdir ($directory | path join $sub) }
            $"From: sender@example.com\nTo: test@example.com\nSubject: ($message.id)\nMessage-ID: <($message.id)@example.com>\nDate: Wed, 7 Oct 2026 12:00:00 +0000\n\nBody\n"
            | save ($directory | path join cur $"1.($message.id).fixture:2,($message.flags)")
        }
    }
    ^notmuch new --quiet

    sync $client
    assert equal (tags one) [inbox]
    assert equal (tags two) [Work]
    assert equal (tags three) [sent]
    assert equal (tags four) [inbox unread]

    let rc = $root | path join state mbsyncrc
    assert equal (ls -l $rc | get mode.0) "rw-------"
    let generated = open --raw $rc
    assert str contains $generated $"PassCmd \"(do $tool "echo") lookup service email-imap account 'test@example.com'\""
    assert str contains $generated "Patterns INBOX * ![Gmail]* \"[Gmail]/All Mail\""

    # Archive, add a label with a space, and remove a label.
    ^notmuch tag -inbox -- id:one@example.com
    ^notmuch tag "+Label Two" -Work -- id:two@example.com
    sync $client
    assert equal (folder-files $account INBOX one) []
    assert equal (folder-files $account "Label Two" two | length) 1
    assert str contains (folder-files $account "Label Two" two | first | path basename) ":2,S"
    assert equal (folder-files $account Work two) []
    assert equal (tags one) []
    assert equal (tags two) ["Label Two"]

    # Simulate the server adding a label and archiving a message.
    for sub in [cur new tmp] { mkdir ($account | path join Remote $sub) }
    cp ($account | path join "[Gmail]/All Mail" cur "1.three.fixture:2,S") ($account | path join Remote cur "2.three.server:2,S")
    rm ($account | path join INBOX cur "1.four.fixture:2,")
    sync $client
    assert equal (tags three) [Remote sent]
    assert equal (tags four) [unread]

    let lock = $root | path join state personal.lock
    mkdir $lock
    $nu.pid | save ($lock | path join pid)
    let busy = do { ^nu --no-config-file $client sync } | complete
    assert equal $busy.exit_code 75
    assert str contains $busy.stdout "Sync already running: personal"
    rm --recursive $lock

    let missing = do { ^nu --no-config-file $signed_out sync } | complete
    assert equal $missing.exit_code 77
    assert str contains $missing.stderr "No account is signed in"

    let send = do { ^nu --no-config-file $client send -oi -f test@example.com -t } | complete
    assert equal ($send.stdout | str trim) $"--file ($root)/state/msmtprc -oi -f test@example.com -t"
    let read_from = do { ^nu --no-config-file $client send -oi -t } | complete
    assert str contains $read_from.stdout "--read-envelope-from -oi -t"

    rm --recursive $root
}

def write-client [
    root: string
    name: string
    source: string
    substitutions: record
] {
    let path = $root | path join $name
    $substitutions | transpose key value | reduce --fold (open --raw $source) {|it, text|
        $text | str replace --all ($"@($it.key)@" | to json) ($it.value | to json)
    } | save $path
    assert not ((open --raw $path) =~ '"@[a-z_]+@"') "a placeholder is not substituted"
    $path
}

def sync [client: string] {
    let result = do { ^nu --no-config-file $client sync } | complete
    assert equal $result.exit_code 0 ($result.stdout + $result.stderr)
}

def tags [id: string] {
    ^notmuch search --output=tags --exclude=false $"id:($id)@example.com" | lines | sort
}

def folder-files [account: string, folder: string, id: string] {
    ^notmuch search --output=files --exclude=false $"id:($id)@example.com"
    | lines
    | where {|it| ($it | path dirname | path dirname) == ($account | path join $folder) }
}
