import console from "node:console";
import { spawnSync } from "node:child_process";
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { defineCatalog, validateSpec } from "@json-render/core";
import { runTui } from "@json-render/tui";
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
  terminal-ui review SPEC.json BREAKDOWN.html [RESULT.json]
  terminal-ui picker TITLE ITEMS.json
  terminal-ui mcp`;

function readJson(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

export function reviewKeys(openBreakdown) {
  return ({ name, ctrl, alt, shift, alone, event }) => {
    if (name !== "enter" || ctrl || alt || shift || !alone || event !== "press")
      return false;
    openBreakdown();
    return true;
  };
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
      const app = runTui({
        spec,
        actions,
        agent: agentServer({ name, allow: allowAgent(spec) }),
        keys: breakdown
          ? reviewKeys(() => {
              const opener = process.env.SYSINIT_TERMINAL_UI_OPEN;
              const opened =
                opener &&
                spawnSync(opener, [breakdown], {
                  stdio: "ignore",
                  timeout: 5000,
                });
              if (!opened || opened.status !== 0) {
                app.session.setValue(
                  "/breakdownHint",
                  `Could not open the breakdown. File at ${breakdown}`,
                );
              }
            })
          : undefined,
      });
      const { exitCode, result } = await app.done();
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
