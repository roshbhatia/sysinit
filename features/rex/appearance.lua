-- The app's settings are written to its preferences by Nix. A theme has no
-- preference to write: it is imported through the app, which stores it.
rex.action({
  name = "sysinit_apply_appearance",
  title = "Import the sysinit Theme",
  run = function()
    rex.client.queue("client.theme.import", { path = sysinit.theme })
  end,
})

-- Rex names these "Float Pane" and "Move Pane Left"; this adds the wording
-- the palette is searched with.
rex.action({
  name = "sysinit_float_pane",
  title = "Move Pane to Floating",
  category = "Pane",
  run = function()
    rex.client.queue("pane.float")
  end,
})
