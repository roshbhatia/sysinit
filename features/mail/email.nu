# Gmail in terminal Emacs, backed by notmuch, mbsync, and msmtp.
#
# Accounts come from the accounts file. Without an account name, commands use
# the last opened account, or the first one listed.

const state_dir = "@state_dir@"
const secret_service = "email-imap"

const system_tags = [
    unread
    flagged
    replied
    passed
    draft
    attachment
    signed
    encrypted
    new
    sent
]

const not_signed_in = 77

def main [
  account?: string # Account name from `email accounts`.
  ...emacs_args: string # Extra Emacs arguments after --.
] {
    let selected = resolve-account $account

    $env.NOTMUCH_CONFIG = "@config@"
    $env.EMAIL_ACCOUNT = $selected.name
    # Emacs runs `email sync` and `email send` through this path.
    $env.EMAIL_BIN = $env.CURRENT_FILE

    # notmuch-emacs needs a database; `email sync` owns indexing after that.
    if (do { ^"@notmuch@" count } | complete).exit_code != 0 {
        ^"@notmuch@" new --quiet
        if $env.LAST_EXIT_CODE != 0 { exit $env.LAST_EXIT_CODE }
    }

    exec "@emacs@" -nw -q --load "@init@" --funcall sysinit-mail-open ...$emacs_args
}

# List configured accounts and whether each one is signed in.
def "main accounts" [] {
    let last = last-account

    load-accounts | each {|it|
        {
            name: $it.name
            address: $it.address
            signed_in: (signed-in $it)
            last: ($it.name == $last)
            path: $it.path
        }
    }
}

# Store a Gmail app password for an account and check that IMAP accepts it.
def "main auth" [
  account: string # Account name from `email accounts`.
] {
    let selected = resolve-account $account
    let password = input -s $"App password for ($selected.address): " | str replace --all --regex '\s' ''
    print ""

    if ($password | str length) != 16 {
        error make {
            msg: "A Gmail app password has 16 letters. Create one at https://myaccount.google.com/apppasswords."
        }
    }

    store-secret $selected.address $password
    mkdir $selected.path
    let rc = write-configs

    let result = do { ^"@mbsync@" --config $rc.mbsync --list $selected.name } | complete

    if $result.exit_code != 0 {
        print --stderr --no-newline ($result.stdout + $result.stderr)
        print --stderr $"Gmail rejected the app password for ($selected.address)."
        print --stderr "App passwords require 2-Step Verification. Create a new one at https://myaccount.google.com/apppasswords and run `email auth` again."
        exit 1
    }

    print $"Signed in: ($selected.name). Run `email sync` to download mail."
}

# Sync signed-in accounts with Gmail over IMAP.
#
# Exits 75 when another sync holds an account's lock, so callers can retry,
# and 77 when no account is signed in.
def "main sync" [
  account?: string # Sync only this account.
] {
    $env.NOTMUCH_CONFIG = "@config@"

    let accounts = load-accounts
    let candidates = if $account == null {
        $accounts
    } else {
        [
            (resolve-account $account)
        ]
    }
    let targets = $candidates | where {|it| signed-in $it }

    if ($targets | is-empty) {
        print --stderr "No account is signed in. Run `email auth <account>`."
        exit $not_signed_in
    }

    let rc = write-configs
    let statuses = $targets | each {|it| sync-account $it $accounts $rc.mbsync }

    exit (if 1 in $statuses { 1 } else if 75 in $statuses { 75 } else { 0 })
}

# Send a message read from stdin through Gmail SMTP, like sendmail.
#
# msmtp picks the account whose address matches -f, or the From header.
def --wrapped "main send" [
  ...args: string # sendmail arguments, such as -t or -f <address>.
] {
    let rc = write-configs
    let from = if ($args | any {|it| $it in ["-f" "--from"] or ($it | str starts-with "--from=") }) {
        []
    } else {
        [--read-envelope-from]
    }

    exec "@msmtp@" --file $rc.msmtp ...$from ...$args
}

# Write the generated mbsync and msmtp configuration and print their paths.
def "main config" [] {
    write-configs
}

def sync-account [account: record, accounts: list<any>, rc: string] {
    let lock = $state_dir | path join $"($account.name).lock"

    if not (acquire-lock $lock) {
        print $"Sync already running: ($account.name); changes sync on the next pass."
        return 75
    }

    let status = try {
        index $accounts
        let revision = current-revision
        push $account $accounts

        let result = do { ^"@mbsync@" --config $rc $account.name } | complete
        print --no-newline $result.stdout

        # Index whatever mbsync wrote, even after a partial failure.
        index $accounts

        if $result.exit_code == 0 {
            $"($revision.uuid) ($revision.number)" | save --force ($state_dir | path join $"($account.name).lastmod")
            0
        } else {
            print --stderr --no-newline $result.stderr
            1
        }
    } catch {|error|
        print --stderr $error.msg
        1
    }

    rm --recursive --force $lock
    $status
}

# Apply local label changes to the maildir folders that mbsync uploads.
def push [account: record, accounts: list<any>] {
    let state_file = $state_dir | path join $"($account.name).lastmod"
    let revision = current-revision
    let saved = if ($state_file | path exists) {
        open --raw $state_file | str trim | split row " "
    } else {
        []
    }
    let range = if ($saved | length) == 2 and $saved.0 == $revision.uuid {
        $" and lastmod:(($saved.1 | into int) + 1)..($revision.number)"
    } else {
        ""
    }
    let root = $account.path

    for message in (messages $"path:\"(account-scope $account)/**\" and not tag:new($range)") {
        let files = $message.files | each {|file| file-folder $file [$account] } | compact
        if ($files | is-empty) { continue }

        let have = $files | where {|it| (folder-tag $it.folder) != null } | get folder | uniq
        let want = $message.tags | where {|it| label-tag $it $accounts } | each {|it| tag-folder $it }

        for folder in ($want | where {|it| $it not-in $have }) {
            let source = $files | first | get file
            let flags = $source | path basename | parse --regex ':2,(?<flags>[A-Za-z]*)$' | get --optional 0.flags | default ""
            let target = $root | path join $folder
            for sub in [cur new tmp] { mkdir ($target | path join $sub) }
            let name = $"(date now | format date '%s').(random chars --length 16).email:2,($flags)"
            cp $source ($target | path join cur $name)
        }

        # Expunging from Trash or Spam deletes permanently, so those stay one-way.
        let removed = $have | where {|it| $it not-in $want and $it not-in ["[Gmail]/Trash" "[Gmail]/Spam"] }
        for file in ($files | where {|it| $it.folder in $removed }) {
            rm --force $file.file
        }
    }
}

# Index new files, then set label tags from the folders that hold each message.
def index [accounts: list<any>] {
    let before = try { current-revision } catch { null }
    notmuch new --quiet
    let after = current-revision

    let query = if $before == null or $before.uuid != $after.uuid {
        "*"
    } else if $after.number > $before.number {
        $"lastmod:($before.number + 1)..($after.number) or tag:new"
    } else {
        "tag:new"
    }

    let lines = messages $query | each {|message|
        let folders = $message.files | each {|file| file-folder $file $accounts } | compact | get folder
        if ($folders | is-empty) { return null }

        let from_folders = $folders | each {|it| folder-tag $it } | compact | uniq
        let extra = if "[Gmail]/Sent Mail" in $folders { [sent] } else { [] }
        let wanted = $from_folders | append $extra
        let added = $wanted | where {|it| $it not-in $message.tags }
        let removed = $message.tags | where {|it| ($it == new) or ((label-tag $it $accounts) and $it not-in $from_folders) }

        if ($added | is-empty) and ($removed | is-empty) { return null }

        let operations = ($added | each {|it| "+" + (hex-tag $it) }) ++ ($removed | each {|it| "-" + (hex-tag $it) })
        $"($operations | str join ' ') -- id:\"($message.id | str replace --all '"' '""')\""
    } | compact

    if ($lines | is-not-empty) {
        $lines | str join "\n" | notmuch tag --batch
    }
}

def messages [query: string] {
    notmuch show --format=json --body=false --entire-thread=false --exclude=false $query
    | from json
    | each {|thread| thread-messages $thread }
    | flatten
}

def thread-messages [nodes: list<any>] {
    $nodes | each {|node|
        let message = $node.0
        let here = if $message != null and ($message.match? | default false) {
            [{id: $message.id tags: $message.tags files: $message.filename}]
        } else {
            []
        }
        $here | append (thread-messages $node.1)
    } | flatten
}

def file-folder [file: string, accounts: list<any>] {
    let parts = $file | path split
    let owner = $accounts | where {|it| $file | str starts-with ($it.path + "/") }

    if ($owner | is-empty) or ($parts | length) < 3 or ($parts | get (($parts | length) - 2)) not-in [cur new] {
        return null
    }

    let root = $owner | first | get path | path split | length
    let folder = $parts | skip $root | drop 2 | str join "/"
    {file: $file, folder: $folder}
}

def folder-tag [folder: string] {
    match $folder {
        INBOX => "inbox"
        "[Gmail]/Trash" => "trash"
        "[Gmail]/Spam" => "spam"
        _ => (if ($folder | str starts-with "[Gmail]") { null } else { $folder })
    }
}

def tag-folder [tag: string] {
    match $tag {
        inbox => "INBOX"
        trash => "[Gmail]/Trash"
        spam => "[Gmail]/Spam"
        _ => $tag
    }
}

# A label tag maps to a folder and back to itself, and stays inside the account.
def label-tag [tag: string, accounts: list<any>] {
    let segments = $tag | split row "/"

    (
        $tag not-in $system_tags
        and $tag not-in $accounts.name
        and (folder-tag (tag-folder $tag)) == $tag
        and ($segments | all {|it| $it not-in ["" "." ".." cur new tmp] })
    )
}

# notmuch batch syntax hex-encodes tags outside this character set.
def hex-tag [tag: string] {
    $tag | split chars | each {|char|
        if ($char =~ '^[A-Za-z0-9+_@=.,-]$') {
            $char
        } else {
            $char | encode utf-8 | encode hex | split chars | chunks 2 | each {|pair| "%" + ($pair | str join) } | str join
        }
    } | str join
}

def account-scope [account: record] {
    let database = notmuch config get database.path | str trim | path expand --no-symlink
    $account.path | path relative-to $database
}

def current-revision [] {
    let fields = notmuch count --lastmod --exclude=false "*" | str trim | split row "\t"
    {
        uuid: $fields.1
        number: ($fields.2 | into int)
    }
}

def --wrapped notmuch [...args: string] {
    let result = $in | do { ^"@notmuch@" ...$args } | complete

    if $result.exit_code != 0 {
        error make {msg: $"notmuch ($args.0) failed: ($result.stderr | str trim)"}
    }

    $result.stdout
}

def acquire-lock [lock: string] {
    mkdir ($lock | path dirname)

    if (do { ^"@mkdir@" $lock } | complete).exit_code == 0 {
        $nu.pid | save --force ($lock | path join pid)
        return true
    }

    let holder = try {
        open --raw ($lock | path join pid) | str trim | into int
    } catch {
        null
    }

    if $holder != null and (ps | where pid == $holder | is-not-empty) {
        return false
    }

    rm --recursive --force $lock
    (do { ^"@mkdir@" $lock } | complete).exit_code == 0
}

def write-configs [] {
    let accounts = load-accounts
    let mbsync = $state_dir | path join mbsyncrc
    let msmtp = $state_dir | path join msmtprc

    let channels = $accounts | each {|it|
        let root = $it.path
        [
            $"IMAPAccount ($it.name)"
            "Host imap.gmail.com"
            "Port 993"
            $"User ($it.address)"
            $"PassCmd \"(pass-command $it.address)\""
            "TLSType IMAPS"
            "AuthMechs LOGIN"
            ""
            $"IMAPStore ($it.name)-remote"
            $"Account ($it.name)"
            ""
            $"MaildirStore ($it.name)-local"
            $"Path \"($root)/\""
            $"Inbox \"($root)/INBOX\""
            "SubFolders Verbatim"
            ""
            $"Channel ($it.name)"
            $"Far :($it.name)-remote:"
            $"Near :($it.name)-local:"
            # Starred is the F flag and Important is Gmail's own ranking, not labels.
            "Patterns INBOX * ![Gmail]* \"[Gmail]/All Mail\" \"[Gmail]/Sent Mail\" \"[Gmail]/Drafts\" \"[Gmail]/Trash\" \"[Gmail]/Spam\""
            "Create Both"
            "Expunge Both"
            "SyncState *"
            ""
        ] | str join "\n"
    }

    let smtp = $accounts | each {|it|
        [
            $"account ($it.name)"
            $"from ($it.address)"
            $"user ($it.address)"
            $"passwordeval \"(pass-command $it.address)\""
            ""
        ] | str join "\n"
    }

    let defaults = [
        "defaults"
        "host smtp.gmail.com"
        "port 587"
        "tls on"
        "tls_starttls on"
        "auth plain"
        ""
    ] | str join "\n"

    write-private $mbsync ($channels | str join "\n")
    write-private $msmtp ($defaults + "\n" + ($smtp | str join "\n"))
    {mbsync: $mbsync, msmtp: $msmtp}
}

def write-private [path: string, content: string] {
    let directory = $path | path dirname
    mkdir $directory
    ^"@chmod@" 700 $directory

    let temporary = $"($path).($nu.pid)"
    $content | save --force $temporary
    ^"@chmod@" 600 $temporary
    mv --force $temporary $path
}

def secret-lookup [address: string] {
    if "@platform@" == "darwin" {
        [
            find-generic-password
            -s
            $secret_service
            -a
            $address
            -w
        ]
    } else {
        [lookup service $secret_service account $address]
    }
}

def pass-command [address: string] {
    let args = secret-lookup $address | each {|it| if $it == $address { $"'($it)'" } else { $it } }
    ["@secret_tool@"] | append $args | str join " "
}

def signed-in [account: record] {
    let args = if "@platform@" == "darwin" {
        [find-generic-password -s $secret_service -a $account.address]
    } else {
        secret-lookup $account.address
    }
    let result = do { ^"@secret_tool@" ...$args } | complete

    $result.exit_code == 0 and ($result.stdout | str trim | is-not-empty)
}

def store-secret [address: string, password: string] {
    let result = if "@platform@" == "darwin" {

        # `security -i` reads the command from stdin, keeping the password out of argv.
        $"add-generic-password -U -s ($secret_service) -a ($address) -l \"email IMAP ($address)\" -w ($password)\n"
        | do { ^"@secret_tool@" -i }
        | complete
    } else {
        $password | do { ^"@secret_tool@" store --label $"email IMAP ($address)" service $secret_service account $address } | complete
    }

    if $result.exit_code != 0 {
        error make {msg: $"Could not store the app password: ($result.stderr | str trim)"}
    }
}

def load-accounts [] {
    let accounts_file = "@accounts@"

    if not ($accounts_file | path exists) {
        error make {msg: "Mail accounts are not configured. See the email setup guide."}
    }

    let accounts = open $accounts_file

    for it in $accounts {

        # Names and addresses are interpolated into generated configs and shell commands.
        if not ($it.name =~ '^[A-Za-z0-9_-]+$') or not ($it.address =~ '^[^\s''"\\]+@[^\s''"\\]+$') or not ($it.path | str starts-with "/") {
            error make {msg: $"Invalid mail account in ($accounts_file): ($it | to nuon)"}
        }
    }

    $accounts
}

def last-account [] {
    let state_file = "@state@"

    if ($state_file | path exists) {
        open --raw $state_file | str trim
    } else {
        ""
    }
}

def resolve-account [name?: string] {
    let accounts = load-accounts
    let last = last-account

    let wanted = if $name != null {
        $name
    } else if $last in $accounts.name {
        $last
    } else {
        $accounts | first | get name
    }

    let matches = $accounts | where name == $wanted

    if ($matches | is-empty) {
        error make {msg: $"Unknown mail account: ($wanted). Configured: ($accounts.name | str join ', ')."}
    }

    $matches | first
}
