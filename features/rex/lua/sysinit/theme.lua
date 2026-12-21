-- The app's settings are written to its preferences by Nix. A theme has no
-- preference to write: it is imported through the app, which stores it.
rex.action({
  name = "sysinit_apply_appearance",
  title = "Import the sysinit Theme",
  run = function()
    rex.client.queue("client.theme.import", { path = sysinit.theme })
  end,
})
