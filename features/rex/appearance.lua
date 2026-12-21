-- Rex keeps appearance in each client's settings, so the Nix-owned values are
-- applied through client actions instead of rex.set.
rex.action({
  name = "sysinit_apply_appearance",
  title = "Apply sysinit Theme and Font",
  run = function()
    rex.client.queue("client.theme.import", { path = sysinit.theme })
    rex.client.queue("client.setting.terminal.typography.font", { value = sysinit.font })
    rex.client.queue("client.setting.terminal.typography.size", { value = sysinit.fontSize })
    rex.client.queue(
      "client.setting.terminal.advanced_fonts.fallback_fonts",
      { value = sysinit.fallbackFonts }
    )
    rex.client.queue("client.setting.terminal.advanced_fonts.ligatures", { value = true })
    rex.client.queue("client.setting.terminal.shell.command", { value = sysinit.shell })
    rex.client.queue("client.setting.interface.appearance.tint", { value = true })
    rex.client.queue("client.setting.interface.toolbar.layout", { value = "left" })
    rex.client.queue("client.setting.interface.active_panes.active_border", { value = true })
    rex.client.queue("client.setting.terminal.cursor.style", { value = "bar" })
    rex.client.queue("client.setting.terminal.selection.copy_on_select", { value = true })
    rex.client.queue("client.setting.terminal.scrolling.smooth", { value = true })
    -- The review link printed after each agent turn opens without a prompt.
    rex.client.queue("client.setting.terminal.links.custom_schemes", { value = "always" })
    -- Agents report their status to Rex; Rex raises the notifications.
    rex.client.queue("client.setting.notifications.activity.tab_activity", { value = true })
    rex.client.queue("client.setting.notifications.activity.system_notifications", { value = true })
    rex.client.queue("client.setting.notifications.activity.dock_badge", { value = true })
    -- Go to Anything, the pane picker, is unavailable without the quick switcher.
    rex.client.queue("client.setting.developer.mode.enabled", { value = true })
    rex.client.queue("client.setting.developer.experimental.new_quick_switcher", { value = true })
  end,
})
