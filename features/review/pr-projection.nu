use ../github/gh-pr-state.nu github

export def ci-projection [report: record, output: path, selected?: string] {
    let workflows = $report.files
    | get path
    | where {|path| $path =~ '^\.github/workflows/[^/]+\.ya?ml$' }
    | sort
    if $selected != null and $selected not-in $workflows { error make {msg: 'Select a changed GitHub Actions workflow'} }
    if $selected == null and ($workflows | length) > 1 {
        return {
            status: unavailable
            reason: $"Select the workflow with --workflow: ($workflows | str join ', ')"
            workflows: $workflows
        }
    }
    let workflow = $selected | default ($workflows | get 0?)

    if $workflow == null {
        return {status: unavailable, reason: 'No changed GitHub Actions workflow'}
    }

    let source = $output | path join repository
    let result = try {
        let comparison = github ((date now) + 20sec) api $"repos/($report.repository)/compare/($report.base)...($report.head)" --jq '.merge_base_commit.sha' | str trim
        if $comparison !~ '^[0-9a-f]{40}$' { error make {msg: 'GitHub returned no comparison base'} }

        mkdir $source
        ^git -C $source init --quiet
        let remote = $"https://github.com/($report.repository).git"
        let revisions = [$comparison $report.head] | uniq

        with-env {GIT_TERMINAL_PROMPT: '0'} {
            let fetch = ^timeout 60 git -C $source -c credential.helper= -c 'credential.helper=!gh auth git-credential' fetch --quiet --no-tags --depth=1 $remote ...$revisions | complete
            if $fetch.exit_code != 0 { error make {msg: ($fetch.stderr | str trim)} }
        }

        ^git -C $source update-ref HEAD $report.head
        let definitions = $source | path join .github projections
        mkdir $definitions
        {
            id: ci
            title: $"GitHub Actions jobs in ($workflow)"
            extractor: github-actions-jobs
            renderer: github-actions
            inputs: {workflowPath: $workflow}
        } | to json | save ($definitions | path join ci.json)

        let range = $"($comparison)..($report.head)"
        let html = $output | path join ci.html
        let png = $output | path join ci.png
        let data = $output | path join ci.json
        let comparison_result = ^timeout 60 projections -C $source compare $range -p ci --no-cache --output $data --html $html | complete
        if $comparison_result.exit_code != 0 {
            error make {
                msg: ($comparison_result.stderr | str trim)
            }
        }

        let rendered = ^timeout 60 projections -C $source compare $range -p ci --no-cache --png $png --width 1650 --height 1120 --theme dark --fit --focus changes --timeout 35 | complete
        {
            status: ready
            workflow: $workflow
            base: $comparison
            head: $report.head
            data: $data
            html: $html
            png: (if ($png | path exists) { $png })
            preview_error: (
                if $rendered.exit_code != 0 {
                    $rendered.stderr | str trim
                }
            )
        }
    } catch {|error|
        {status: unavailable, workflow: $workflow, reason: $error.msg}
    }
    if ($source | path exists) { rm --recursive $source }
    $result
}
