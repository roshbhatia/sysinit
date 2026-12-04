import type { Plugin } from "@opencode/plugin/tui";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { createEffect, createRoot } from "solid-js";

export default {
  id: "sysinit.session",
  setup(ctx) {
    if (!process.env.WEZTERM_PANE) return;
    const directory = join(
      process.env.XDG_STATE_HOME || join(homedir(), ".local/state"),
      "opencode",
      "foreground",
    );
    const path = join(directory, String(process.pid));
    mkdirSync(directory, { recursive: true, mode: 0o700 });
    const dispose = createRoot((dispose) => {
      createEffect(() => {
        const route = ctx.ui.router.current();
        if (route.type === "session") {
          writeFileSync(path, route.sessionID, { mode: 0o600 });
        } else {
          rmSync(path, { force: true });
        }
      });
      return dispose;
    });
    return () => {
      dispose();
      rmSync(path, { force: true });
    };
  },
} satisfies Plugin.Definition;
