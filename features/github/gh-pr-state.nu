const fields = 'url,state,isDraft,headRefOid,reviewDecision,mergeStateStatus,statusCheckRollup'
const detail_fields = 'number,title,baseRefOid,changedFiles,files,mergedAt,mergeCommit'

const threads_query = 'query($owner: String!, $repo: String!, $number: Int!, $endCursor: String) {
    repository(owner: $owner, name: $repo) {
        pullRequest(number: $number) {
            latestOpinionatedReviews(first: 100) {
                nodes { author { login } state commit { oid } url }
                totalCount
            }
            reviewThreads(first: 100, after: $endCursor) {
                nodes { isResolved path comments(first: 1) { nodes { url } } }
                pageInfo { hasNextPage endCursor }
            }
        }
    }
}'

export def --wrapped github [deadline: datetime, ...arguments: string] {
    let remaining = ([
        20sec
        ($deadline - (date now))
    ] | math min)

    if $remaining <= 0sec { error make {msg: 'GitHub observation deadline elapsed'} }

    let seconds = ($remaining / 1sec) | into string
    let result = ^timeout --signal=KILL $seconds gh ...$arguments | complete

    if $result.exit_code != 0 {
        let message = $result.stderr | str trim

        error make {
            msg: (
                if $message == '' { $'GitHub observation failed with exit ($result.exit_code)' } else { $message }
            )
        }
    }

    $result.stdout
}

def parse-url [url: string] {
    $url
    | parse --regex '^https://github\.com/(?<owner>[a-zA-Z0-9_.-]+)/(?<repo>[a-zA-Z0-9_.-]+)/pull/(?<number>[1-9][0-9]*)$'
    | first
}

export def inspect [url: string, deadline: datetime, --details] {
    let target = parse-url $url

    if $target == null { error make {msg: 'Expected a canonical GitHub pull request URL'} }

    let requested_fields = if $details { $"($fields),($detail_fields)" } else { $fields }
    let pr = github $deadline pr view $url --json $requested_fields | from json

    let pages = if $pr.state == OPEN {
        (github
            $deadline
            api
            graphql
            --paginate
            --slurp
            -f
            $'query=($threads_query)'
            -f
            $'owner=($target.owner)'
            -f
            $'repo=($target.repo)'
            -F
            $'number=($target.number)'
        )
        | from json
        | get data.repository.pullRequest
    } else {
        []
    }
    let threads = $pages | each {|page| $page.reviewThreads.nodes} | flatten | where isResolved == false
    let opinions = $pages.0?.latestOpinionatedReviews?
    let reviewers = $opinions.nodes? | default [] | each {|review|
        {
            login: $review.author?.login?
            state: $review.state
            commit: $review.commit?.oid?
            url: $review.url
        }
    }
    let unresolved = $threads | length

    {
        url: $pr.url
        head: $pr.headRefOid
        state: $pr.state
        draft: $pr.isDraft
        review: $pr.reviewDecision
        merge_state: $pr.mergeStateStatus
        reviewers: $reviewers
        reviewers_complete: ($opinions != null and ($reviewers | length) == $opinions.totalCount?)
        unresolved_threads: $unresolved
        conversations: ($threads | each {|thread| {path: $thread.path?, url: $thread.comments?.nodes?.0?.url?}})
        checks: ($pr.statusCheckRollup | each {|check|
            {
                name: ($check.name? | default $check.context? | default '')
                state: ($check.conclusion? | default '' | if $in == '' {
                    $check.status? | default $check.state?
                } else {
                    $in
                })
            }
        } | sort-by name state)
        ready: (
            $pr.state == OPEN and not $pr.isDraft and $pr.reviewDecision == APPROVED and $pr.mergeStateStatus == CLEAN and $unresolved == 0
        )
    } | merge (if $details {
        {
            number: $pr.number
            title: $pr.title
            base: $pr.baseRefOid
            changed_files: $pr.changedFiles
            files: $pr.files
            merged_at: $pr.mergedAt
            merge_commit: $pr.mergeCommit?.oid?
        }
    } else {
        {}
    })
}

def snapshot [urls: list<string>, deadline?: datetime] {
    $urls | uniq | each {|url|
        try {
            inspect $url ($deadline | default ((date now) + 40sec))
        } catch {|failure|
            {url: $url, error: $failure.msg}
        }
    }
}

def main [...urls: string] {
    if ($urls | is-empty) { error make {msg: 'Pass one or more canonical GitHub PR URLs'} }

    snapshot $urls | to json --raw | print
}

# GitHub returns the existing subscription for the same PR and event types.
def 'main subscribe' [url: string] {
    if (parse-url $url) == null { error make {msg: 'Expected a canonical GitHub pull request URL'} }

    let events = [review.submitted state.changed head.changed merge_conflict check_suite.status.changed]
    | each {|kind| [--raw-field $'event_types[]=com.github.pull_request.($kind).v1']}
    | flatten
    (github
        ((date now) + 20sec)
        api
        --hostname
        github.com
        --method
        POST
        event-subscriptions
        --raw-field
        $'resource_url=($url)'
        ...$events
    )
    | from json
    | select id resource_url expires_at
    | to json --raw
    | print
}

def 'main watch' [
    --interval: duration = 1min
    --timeout: duration = 30min
    --until: string = ready
    ...urls: string
] {
    if ($urls | is-empty) or $interval <= 0sec or $timeout <= 0sec {
        error make {msg: 'Pass PR URLs and positive interval and timeout values'}
    }

    if ($urls | any {|url| (parse-url $url) == null}) {
        error make {msg: 'Expected canonical GitHub pull request URLs'}
    }

    if $until not-in [ready closed] { error make {msg: '--until accepts ready or closed'} }

    let deadline = (date now) + $timeout

    mut previous = []

    loop {
        if (date now) >= $deadline { exit 8 }

        let current = snapshot $urls $deadline

        for row in $current {
            if $row not-in $previous {
                $row | to json --raw | print
            }
        }

        let remaining = $deadline - (date now)

        if $remaining <= 0sec { exit 8 }

        if ($current | all {|row| $row.state? in [MERGED CLOSED] or ($until == ready and $row.ready? == true)}) {
            return
        }

        $previous = $current

        sleep ([$remaining $interval] | math min)
    }
}
