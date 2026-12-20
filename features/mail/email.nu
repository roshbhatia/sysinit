# Gmail in terminal Emacs, backed by notmuch and Lieer.
#
# Accounts come from the accounts file. Without an account name, commands use
# the last opened account, or the first one listed.
def main [
  account?: string # Account name from `email accounts`.
  ...emacs_args: string # Extra Emacs arguments after --.
] {
    let selected = resolve-account $account

    $env.NOTMUCH_CONFIG = "@config@"
    $env.EMAIL_ACCOUNT = $selected.name
    # Emacs runs `email sync` through this path.
    $env.EMAIL_BIN = $env.CURRENT_FILE

    ^"@notmuch@" new --quiet

    if $env.LAST_EXIT_CODE != 0 { exit $env.LAST_EXIT_CODE }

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

# Sign in to Gmail in the browser and store the account's OAuth token.
def "main auth" [
  account: string # Account name from `email accounts`.
  ...gmi_args: string # Extra `gmi auth` arguments after --.
] {
    let selected = resolve-account $account

    $env.NOTMUCH_CONFIG = "@config@"

    # Lieer writes the OAuth token into the account directory.
    ^"@chmod@" 700 $selected.path

    ^"@notmuch@" new --quiet

    if $env.LAST_EXIT_CODE != 0 { exit $env.LAST_EXIT_CODE }

    exec "@gmi@" auth --path $selected.path ...$gmi_args
}

# Sync signed-in accounts with Gmail.
#
# Exits 75 when another sync holds an account's lock, so callers can retry.
def "main sync" [
  account?: string # Sync only this account.
] {
    $env.NOTMUCH_CONFIG = "@config@"

    let targets = if $account == null {
        load-accounts | where {|it| signed-in $it }
    } else {
        [
            (resolve-account $account)
        ] | where {|it| signed-in $it }
    }

    if ($targets | is-empty) {
        error make {msg: "No account is signed in. Run `email auth <account>`."}
    }

    let statuses = $targets | each {|it|
        let result = do { ^"@gmi@" sync --path $it.path } | complete
        let output = $result.stdout + $result.stderr

        if $result.exit_code == 0 {
            print --no-newline $output
            0
        } else if ($output | str contains "failed to lock repository") {
            print $"Sync already running: ($it.name); changes sync on the next pass."
            75
        } else {
            print --stderr --no-newline $output
            1
        }
    }

    exit (if 1 in $statuses { 1 } else if 75 in $statuses { 75 } else { 0 })
}

def load-accounts [] {
    let accounts_file = "@accounts@"

    if not ($accounts_file | path exists) {
        error make {msg: "Mail accounts are not configured. See the email setup guide."}
    }

    open $accounts_file
}

def last-account [] {
    let state_file = "@state@"

    if ($state_file | path exists) {
        open --raw $state_file | str trim
    } else {
        ""
    }
}

def signed-in [account: record] {
    ($account.path | path join ".credentials.gmailieer.json" | path exists)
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
