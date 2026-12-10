import console from "node:console";
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { defineCatalog, validateSpec } from "@json-render/core";
import { runTui, standardComponents } from "@json-render/tui";
import { standardComponentDefinitions as components } from "@json-render/tui/catalog";
import { schema } from "@json-render/tui/schema";
import { agentServer } from "tui/agent";
import { z } from "zod";

const item = z.object({ value: z.string().min(1), label: z.string() });
const items = z.array(item);
const filter = z.object({
  items,
  query: z.string(),
  target: z.string().startsWith("/"),
});

export const catalog = defineCatalog(schema, {
  components: Object.fromEntries(
    [
      "Stack",
      "Text",
      "Markdown",
      "Listbox",
      "Table",
      "Input",
      "Tabs",
      "Meter",
      "Button",
      "ScrollArea",
    ].map((name) => [name, components[name]]),
  ),
  actions: {
    filterItems: { params: filter, description: "Filter list items by label." },
  },
});

export const actions = {
  filterItems(parameters, { setState }) {
    const { items: candidates, query, target } = filter.parse(parameters);
    const search = query.trim().toLowerCase();
    setState(
      target,
      candidates.filter(({ label }) => label.toLowerCase().includes(search)),
    );
  },
};

export function validate(input) {
  const checked = catalog.validate(input);
  if (!checked.success) throw new Error(checked.error.message);
  const { valid, issues } = validateSpec(checked.data);
  if (!valid) throw new Error(issues.map(({ message }) => message).join("\n"));
  return checked.data;
}

export function picker(title, input) {
  const candidates = items.min(1).parse(input);
  if (
    new Set(candidates.map(({ value }) => value)).size !== candidates.length
  ) {
    throw new Error("Picker values must be unique");
  }

  return {
    root: "root",
    state: { candidates, matches: candidates, filter: "", selected: "" },
    elements: {
      root: {
        type: "Stack",
        props: { direction: "vertical", gap: 1, border: "rounded", title },
        children: ["filter", "choices"],
      },
      filter: {
        type: "Input",
        props: { label: "Filter", value: { $bindState: "/filter" }, size: 2 },
        children: [],
        on: {
          change: {
            action: "filterItems",
            params: {
              items: { $state: "/candidates" },
              query: { $state: "/filter" },
              target: "/matches",
            },
          },
        },
      },
      choices: {
        type: "Listbox",
        children: [],
        props: {
          label: "Choices",
          items: { $state: "/matches" },
          value: { $bindState: "/selected" },
          activation: "manual",
        },
        on: {
          select: {
            action: "exit",
            params: { result: { $state: "/selected" } },
          },
        },
      },
    },
  };
}

export function allowAgent(spec) {
  const hasWatches = Object.values(spec.elements).some(({ watch }) => watch);
  return ({ action, component, ref }) => {
    if (action === "focus") return true;
    const input = spec.elements[ref];
    return (
      !hasWatches &&
      action === "type" &&
      component === "input" &&
      input?.on?.change?.action === "filterItems"
    );
  };
}

const usage = `Usage:
  terminal-ui catalog
  terminal-ui check SPEC.json
  terminal-ui view SPEC.json [RESULT.json]
  terminal-ui review SPEC.json BREAKDOWN.md [RESULT.json]
  terminal-ui picker TITLE ITEMS.json
  terminal-ui mcp`;

function readJson(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

export function reviewKeys(openBreakdown, inspect, sections = []) {
  const motion = { h: "left", j: "down", k: "up", l: "right" };
  return (key, frame) => {
    const { name, text, ctrl, alt, shift, alone, event } = key;
    if (
      name === "char" &&
      !ctrl &&
      !alt &&
      !shift &&
      event !== "release" &&
      sections.length &&
      frame
    ) {
      const tabs = frame.focusables.find(({ id }) => id === "tabs/list");
      const body = frame.focusables.find(({ id }) =>
        sections.some(
          (section) =>
            id === section + "/content" || id === section + "/viewport",
        ),
      );
      if (
        tabs &&
        body &&
        (frame.focused === tabs.id || frame.focused === body.id)
      ) {
        if (text === "q" && alone && event === "press")
          return inspect?.("q") ?? false;
        if (Object.hasOwn(motion, text)) {
          const target = text === "h" || text === "l" ? tabs : body;
          frame.focused = target.id;
          target.keys({
            ...key,
            name: motion[text],
            base: motion[text],
            text: "",
          });
          return true;
        }
      }
    }
    if (ctrl || alt || shift || !alone || event !== "press") return false;
    if (name === "enter") {
      openBreakdown();
      return true;
    }
    if (name === "char" && /^[1-9dvgb]$/.test(text) && inspect)
      return inspect(text);
    return false;
  };
}

// Keep the native table's scrolling, selection and mouse behaviour. Tint the
// two fixed-width diffstat columns and reserve the review's navigation keys.
export function reviewTable(context, keys) {
  if (
    context.node.key !== "files" ||
    context.node.props.columns?.[1]?.label !== "Added"
  ) {
    standardComponents.Table(context);
    return;
  }
  const { frame, rect } = context;
  const offset = frame.focusables.length;
  standardComponents.Table(context);
  for (const focus of frame.focusables.slice(offset)) {
    const original = focus.keys;
    focus.keys = (key) => keys(key, frame) || original(key);
  }
  const [added, removed] = context.node.props.columns.slice(-2);
  const right = rect.x + rect.columns;
  const split = right - removed.width;
  const plus = frame.styles.style(frame.theme.success);
  const minus = frame.styles.style(frame.theme.destructive);
  for (let y = rect.y + 1; y < rect.y + rect.rows; y++) {
    for (let x = Math.max(rect.x, split - 1 - added.width); x < right; x++) {
      const at = y * frame.cells.columns + x;
      frame.cells.styles[at] = x < split ? plus : minus;
    }
  }
}

async function main([command, first, second, third, ...extra]) {
  if (extra.length > 0 || (third && command !== "review"))
    throw new Error(usage);
  // The launcher and MCP process must resolve the same short Unix socket path.
  process.env.TMPDIR = "/tmp";
  const name = "sysinit-terminal-ui";

  switch (command) {
    case "mcp":
      if (first) throw new Error(usage);
      agentServer({ name, allow: () => false }).serve();
      return;
    case "catalog":
      if (first) throw new Error(usage);
      console.log(catalog.prompt());
      return;
    case "picker":
      if (!first || !second) throw new Error(usage);
      console.log(JSON.stringify(validate(picker(first, readJson(second)))));
      return;
    case "check":
      if (!first || second) throw new Error(usage);
      validate(readJson(first));
      return;
    case "view":
    case "review": {
      if (!first) throw new Error(usage);
      const spec = validate(readJson(first));
      if (!process.stdin.isTTY || !process.stdout.isTTY) {
        throw new Error("Open this view in a terminal pane");
      }
      const breakdown = command === "review" && second ? resolve(second) : null;
      if (command === "review" && !breakdown) throw new Error(usage);
      const resultPath = breakdown ? third : second;
      const manifest = breakdown && join(dirname(breakdown), "targets.json");
      const targets =
        manifest && existsSync(manifest) ? readJson(manifest) : null;
      let pending;
      let app;
      function launch(command) {
        pending = command;
        app.stop();
        return true;
      }
      function inspect(key) {
        if (key === "q") {
          app.stop();
          return true;
        }
        if (!targets) return false;
        const cli = process.env.SYSINIT_PR_REVIEW_CLI || "pr-review";
        if (key === "b")
          return targets.page ? launch([cli, "browse", targets.page]) : false;
        if (key === "g")
          return targets.graph
            ? launch([
                cli,
                "graph",
                targets.graph,
                ...(targets.image ? ["--image", targets.image] : []),
                ...(targets.page ? ["--page", targets.page] : []),
              ])
            : false;
        if (key === "v")
          return launch(["gh-pr-diff", targets.url, "--tool", "diffview"]);
        const file = key === "d" ? app.session.getValue("/file") : undefined;
        const branch = targets.branches[Number(key) - 1];
        const path = file ?? branch?.file;
        if (!path || !Object.hasOwn(targets.files, path)) return false;
        return launch([
          cli,
          "patch",
          targets.url,
          targets.base,
          targets.head,
          path,
          ...(branch?.line ? [String(branch.line)] : []),
        ]);
      }
      const keys = breakdown
        ? reviewKeys(
            () =>
              launch([
                process.env.SYSINIT_REVIEW_PAGER || "less",
                "-R",
                "-+F",
                "--",
                breakdown,
              ]),
            inspect,
            spec.elements.tabs?.props.value?.$bindState === "/section"
              ? spec.elements.tabs.children
              : [],
          )
        : undefined;
      let outcome;
      do {
        pending = null;
        app = runTui({
          spec,
          actions,
          agent: agentServer({ name, allow: allowAgent(spec) }),
          keys,
          components: targets
            ? {
                Table: (context) => reviewTable(context, keys),
              }
            : undefined,
        });
        outcome = await app.done();
        if (pending) {
          spec.state = { ...app.session.state };
          const [executable, ...args] = pending;
          const child = spawnSync(executable, args, { stdio: "inherit" });
          if (child.status !== 0)
            spec.state.breakdownHint =
              child.error?.message ??
              `${executable} exited with ${child.status ?? child.signal}`;
        }
      } while (pending);
      const { exitCode, result } = outcome;
      if (resultPath) {
        const pending = resultPath + ".pending";
        writeFileSync(
          pending,
          JSON.stringify({ exitCode, result: result ?? null }) + "\n",
          {
            mode: 0o600,
            flag: "wx",
          },
        );
        renameSync(pending, resultPath);
      }
      process.exit(exitCode);
      break;
    }
    default:
      console.log(usage);
      if (command && command !== "--help" && command !== "-h")
        process.exitCode = 1;
  }
}

if (import.meta.main) {
  try {
    await main(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
