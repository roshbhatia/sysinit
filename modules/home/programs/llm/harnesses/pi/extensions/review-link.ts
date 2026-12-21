import type {
  ExtensionAPI,
  ExtensionContext,
} from "@earendil-works/pi-coding-agent";
import { spawn } from "node:child_process";

const WIDGET = "sysinit-review";

function reviewHook(event: string, ctx: ExtensionContext): Promise<string[]> {
  return new Promise((resolve) => {
    const child = spawn("agent-review-link", ["--hook", "--harness", "pi"], {
      stdio: ["pipe", "pipe", "ignore"],
      timeout: 30000,
    });
    let output = "";
    child.stdout.on("data", (chunk) => (output += chunk));
    child.on("error", () => resolve([]));
    child.on("close", () => {
      try {
        const message: unknown = JSON.parse(output).systemMessage;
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
      JSON.stringify({
        hook_event_name: event,
        session_id: ctx.sessionManager.getSessionId(),
        cwd: ctx.cwd,
      }),
    );
  });
}

export default function (pi: ExtensionAPI): void {
  pi.on("before_agent_start", async (_event, ctx) => {
    await reviewHook("UserPromptSubmit", ctx);
    if (ctx.hasUI) ctx.ui.setWidget(WIDGET, undefined);
  });

  // Rex makes on-screen `file://` text clickable, so the link stays above
  // the editor until the next prompt.
  pi.on("agent_settled", async (_event, ctx) => {
    const lines = await reviewHook("Stop", ctx);
    if (ctx.hasUI && lines.length > 0) ctx.ui.setWidget(WIDGET, lines);
  });
}
