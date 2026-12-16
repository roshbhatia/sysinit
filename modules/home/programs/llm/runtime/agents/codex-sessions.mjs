import { spawn } from "node:child_process";
import process from "node:process";
import { createInterface } from "node:readline";

const [executable, scope, threadId] = process.argv.slice(2);
const allCheckouts = scope === "--all-checkouts";
const child = spawn(executable, ["app-server", "--stdio"], {
  stdio: ["pipe", "pipe", "ignore"],
});
const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
child.stdin.on("error", (error) => child.stdout.destroy(error));
child.on("error", (error) => child.stdout.destroy(error));

function send(message) {
  child.stdin.write(JSON.stringify(message) + "\n");
}

async function request(id, method, params) {
  send({ id, method, params });
  for (;;) {
    const { value: line, done } = await lines.next();
    if (done) throw new Error("Codex app-server closed the connection");
    const reply = JSON.parse(line);
    if (reply.id !== id) continue;
    if (reply.error) throw new Error(method);
    return reply.result;
  }
}

try {
  await request(1, "initialize", {
    clientInfo: { name: "sysinit-agents", version: "1" },
  });
  send({ method: "initialized" });
  const data = threadId
    ? [
        (await request(2, "thread/read", { threadId, includeTurns: false }))
          .thread,
      ]
    : (
        await request(2, "thread/list", {
          ...(allCheckouts ? {} : { cwd: process.cwd() }),
          limit: allCheckouts ? 40 : 5,
          sortKey: "updated_at",
          currentAccountOnly: true,
          useStateDbOnly: true,
        })
      ).data;
  const { config } = allCheckouts
    ? { config: {} }
    : await request(3, "config/read", { cwd: process.cwd() });
  process.stdout.write(
    JSON.stringify({
      model: config.model,
      provider: config.model_provider,
      sessions: data.map((thread) => ({
        id: thread.id,
        title: thread.name || thread.preview?.split("\n", 1)[0].slice(0, 120),
        cwd: thread.cwd,
        branch: thread.gitInfo?.branch,
        updated: new Date(thread.updatedAt * 1000).toISOString(),
        model: thread.model,
        provider: thread.modelProvider,
      })),
    }) + "\n",
  );
} catch {
  process.exitCode = 1;
} finally {
  child.stdin.end();
  child.kill();
}
