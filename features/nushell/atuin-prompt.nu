# ExecuteHostCommand leaves the rendered editing line on screen. Start Atuin on
# the following line without printing another copy of the prompt or input.
# Atuin's own pre-execution hook requires the search command to start the host
# command line, so the line break comes from a hook instead of the keybinding.
$env.config.hooks.pre_execution = ($env.config.hooks.pre_execution | append {||
    if (commandline | str starts-with '_atuin_search "# ') {
        print ''
    }
})
