import { beforeEach, expect, mock, test } from "bun:test";
import process from "node:process";

const calls = [];
const hooks = {};
const define = (plugin) => plugin;
mock.module("@opencode/plugin", () => ({ Plugin: { define } }));
mock.module("@opencode/plugin/tui", () => ({ Plugin: { define } }));
mock.module(`${process.env.OPENCODE_PLUGIN_DIR}/sysinit-process.ts`, () => ({
  spawnQuiet: (...args) => calls.push(args),
}));
const edits = (
  await import(`${process.env.OPENCODE_PLUGIN_DIR}/plugins/sysinit-edits.ts`)
).default;
beforeEach(() => {
  calls.length = 0;
});

test("successful patches emit each changed path in the session directory", async () => {
  await edits.setup({
    tool: {
      hook: async (name, callback) => {
        hooks[name] = callback;
      },
    },
    session: {
      get: async () => ({ location: { directory: "/work/feature" } }),
    },
  });
  await hooks["execute.after"]({
    status: "completed",
    tool: "patch",
    sessionID: "resumed",
    result: {
      metadata: { files: [{ file: "one.go" }, { file: "/work/two.go" }, null] },
    },
  });
  const events = calls.map(([, , input]) => JSON.parse(input));
  expect(events.map((event) => event.input.file_path)).toEqual([
    "/work/feature/one.go",
    "/work/two.go",
  ]);
  expect(
    events.every(
      (event) => event.cwd === "/work/feature" && event.tool === "Edit",
    ),
  ).toBe(true);
});

test("failed edits and unrelated tools emit no attribution", async () => {
  await edits.setup({
    tool: {
      hook: async (name, callback) => {
        hooks[name] = callback;
      },
    },
  });
  await hooks["execute.after"]({ status: "error", tool: "edit" });
  await hooks["execute.after"]({ status: "completed", tool: "shell" });
  expect(calls).toHaveLength(0);
});
