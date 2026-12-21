import type { PluginAPI } from "@ampcode/plugin";
import { spawn } from "node:child_process";

export const description = "Shows a review link for the files a turn changed";

function reviewHook(
  event: string,
  session: string,
  cwd: string,
): Promise<string[]> {
  return new Promise((resolve) => {
    const child = spawn("agent-review-link", ["--hook", "--harness", "amp"], {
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
      JSON.stringify({ hook_event_name: event, session_id: session, cwd }),
    );
  });
}

export default function (amp: PluginAPI): void {
  const cwd = (): string =>
    amp.system.workspaceRoot
      ? amp.helpers.filePathFromURI(amp.system.workspaceRoot)
      : process.cwd();

  amp.on("agent.start", async (event) => {
    await reviewHook("UserPromptSubmit", event.thread.id, cwd());
    return {};
  });

  amp.on("agent.end", async (event, ctx) => {
    const lines = await reviewHook("Stop", event.thread.id, cwd());
    if (lines.length > 0) await ctx.ui.notify(lines.join("\n"));
  });
}
