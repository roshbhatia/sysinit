import { beforeEach, expect, mock, test } from "bun:test";
import process from "node:process";
import { setTimeout as settle } from "node:timers/promises";

const calls = [];
const hooks = {};
const listeners = new Map();
const removed = [];
const spawned = [];
const slots = [];
const define = (plugin) => plugin;
const notice = [
  "----------------------------------------",
  "Review turn edits · 2 files · ⌘-click below",
  "file:///state/agent-diff/open/0123456789abcdef-fedcba9876543210.review",
  "----------------------------------------",
].join("\n");
mock.module("node:child_process", () => ({
  spawn: (command, args) => {
    const on = {};
    return {
      on: (name, callback) => (on[name] = callback),
      stdout: { on: (name, callback) => (on[name] = callback) },
      stdin: {
        on: () => {},
        end: (input) => {
          const payload = JSON.parse(input);
          spawned.push([command, args, payload]);
          if (payload.hook_event_name === "Stop")
            on.data(JSON.stringify({ systemMessage: notice }));
          on.close();
        },
      },
    };
  },
}));
mock.module("solid-js", () => ({
  For: "For",
  Show: "Show",
  createSignal: (initial) => {
    let value = initial;
    return [() => value, (update) => (value = update(value))];
  },
}));
mock.module("react/jsx-dev-runtime", () => ({
  jsxDEV: (type, props) => ({ type, props }),
}));
mock.module("@opencode/plugin", () => ({ Plugin: { define } }));
mock.module("@opencode/plugin/tui", () => ({ Plugin: { define } }));
mock.module(`${process.env.OPENCODE_PLUGIN_DIR}/sysinit-process.ts`, () => ({
  spawnQuiet: (...args) => calls.push(args),
}));
const review = (
  await import(`${process.env.OPENCODE_PLUGIN_DIR}/plugins/sysinit-review.tsx`)
).default;
const edits = (
  await import(`${process.env.OPENCODE_PLUGIN_DIR}/plugins/sysinit-edits.ts`)
).default;
const context = {
  data: {
    session: {
      root: (id) => (id === "child" ? "resumed" : id),
      get: () => ({ location: { directory: "/work/feature" } }),
    },
    on: (name, callback) => {
      listeners.set(name, callback);
      return () => removed.push(name);
    },
  },
  ui: {
    router: { current: () => ({ type: "session", sessionID: "resumed" }) },
    tabs: { list: () => [{ sessionID: "tab" }] },
    slot: (claim) => {
      slots.push(claim);
      return () => removed.push("slot");
    },
  },
};
const send = (name, sessionID) => listeners.get(name)({ data: { sessionID } });
const shown = (sessionID) => {
  const tree = slots[0].render({ sessionID });
  return tree.props.when ? tree.props.children.props.children.props.each : [];
};
beforeEach(() => {
  calls.length = 0;
  removed.length = 0;
  spawned.length = 0;
  slots.length = 0;
  listeners.clear();
});

test("a finished turn shows its review link above the composer", async () => {
  const cleanup = review.setup(context);
  expect(slots[0].append).toBe("session.composer.top");
  send("session.execution.started", "resumed");
  send("session.execution.succeeded", "resumed");
  await settle();
  expect(spawned).toEqual(
    ["UserPromptSubmit", "Stop"].map((event) => [
      "agent-review-link",
      ["--hook", "--harness", "opencode"],
      { hook_event_name: event, session_id: "resumed", cwd: "/work/feature" },
    ]),
  );
  expect(shown("child")).toEqual(notice.split("\n").slice(1, 3));
  send("session.execution.started", "resumed");
  await settle();
  expect(shown("resumed")).toEqual([]);
  cleanup();
  expect(removed).toHaveLength(5);
});

test("other terminal sessions and child turns record no review baseline", async () => {
  review.setup(context);
  send("session.execution.started", "foreign");
  send("session.execution.succeeded", "child");
  send("session.execution.interrupted", "tab");
  await settle();
  expect(spawned.map(([, , payload]) => payload.session_id)).toEqual(["tab"]);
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
