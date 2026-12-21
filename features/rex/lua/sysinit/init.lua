-- Loaded by the init.lua that Nix writes, after it sets the `sysinit` table
-- of paths and settings. Order matters in two places: a provider registers
-- with sessions, and bindings come last because they name the actions the
-- other modules define.
require("sysinit.prune")
require("sysinit.theme")
require("sysinit.panes")
require("sysinit.paste")
require("sysinit.copy")
require("sysinit.sessions")
require("sysinit.providers.rex")
require("sysinit.providers.sesh")
require("sysinit.providers.open")
require("sysinit.bindings")
