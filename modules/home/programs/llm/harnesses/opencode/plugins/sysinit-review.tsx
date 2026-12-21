import type { Plugin } from "@opencode/plugin/tui";
import { spawn } from "node:child_process";
import { For, Show, createSignal } from "solid-js";

function reviewHook(event: string, session: string, cwd: string) {
  return new Promise<string[]>((resolve) => {
    const child = spawn(
      "agent-review-link",
      ["--hook", "--harness", "opencode"],
      { stdio: ["pipe", "pipe", "ignore"], timeout: 30000 },
    );
    let output = "";
    child.stdout.on("data", (chunk) => (output += chunk));
    child.on("error", (error) => {
      console.error(`sysinit: agent-review-link: ${error.message}`);
      resolve([]);
    });
    child.on("close", () => {
      try {
        const message = JSON.parse(output).systemMessage;
        resolve(
          typeof message === "string"
            ? message.split("\n").filter((line) => !/^-+$/.test(line))
            : [],
        );
      } catch {
        resolve([]);
      }
    });
    child.stdin.on("error", () => {});
    child.stdin.end(
      JSON.stringify({ hook_event_name: event, session_id: session, cwd }),
    );
  });
}

export default {
  id: "sysinit.review",
  setup(ctx) {
    const [notices, setNotices] = createSignal<Record<string, string[]>>({});
    let pending = Promise.resolve();

    function owns(sessionID: string): boolean {
      if (ctx.data.session.root(sessionID) !== sessionID) return false;
      const route = ctx.ui.router.current();
      return (
        (route.type === "session" &&
          ctx.data.session.root(route.sessionID) === sessionID) ||
        ctx.ui.tabs.list().some((tab) => tab.sessionID === sessionID)
      );
    }

    // The hook keeps one baseline per session, so its calls run in order.
    function run(event: string, sessionID: string): void {
      if (!owns(sessionID)) return;
      const cwd = ctx.data.session.get(sessionID)?.location.directory;
      if (!cwd) return;
      pending = pending.then(async () => {
        const lines = await reviewHook(event, sessionID, cwd);
        setNotices((shown) => ({ ...shown, [sessionID]: lines }));
      });
    }

    const stops = [
      ctx.data.on("session.execution.started", (event) =>
        run("UserPromptSubmit", event.data.sessionID),
      ),
      ctx.data.on("session.execution.succeeded", (event) =>
        run("Stop", event.data.sessionID),
      ),
      ctx.data.on("session.execution.failed", (event) =>
        run("Stop", event.data.sessionID),
      ),
      ctx.data.on("session.execution.interrupted", (event) =>
        run("Stop", event.data.sessionID),
      ),
      // Rex makes on-screen `file://` text clickable; a toast wraps the URL
      // and a synthetic message hides its text, so the link gets its own row.
      ctx.ui.slot({
        append: "session.composer.top",
        render: (input) => {
          const lines = () =>
            notices()[ctx.data.session.root(input.sessionID)] ?? [];
          return (
            <Show when={lines().length > 0}>
              <box flexDirection="column" paddingLeft={2}>
                <For each={lines()}>{(line) => <text>{line}</text>}</For>
              </box>
            </Show>
          );
        },
      }),
    ];
    return () => stops.forEach((stop) => stop());
  },
} satisfies Plugin.Definition;
