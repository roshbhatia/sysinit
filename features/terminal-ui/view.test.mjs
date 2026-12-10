import assert from "node:assert/strict";
import { test } from "node:test";
import { createTestTui } from "@json-render/tui";
import {
  actions,
  allowAgent,
  picker,
  reviewKeys,
  reviewTable,
  validate,
} from "./view.mjs";

test("review motions work from either the tabs or their active panel", () => {
  const sections = ["files", "checks"];
  const keys = reviewKeys(
    () => {},
    () => false,
    sections,
  );
  const app = createTestTui({
    rows: 8,
    keys,
    components: { Table: (context) => reviewTable(context, keys) },
    spec: validate({
      root: "tabs",
      state: { section: "files", file: "a", offset: 0 },
      elements: {
        tabs: {
          type: "Tabs",
          props: {
            items: sections.map((value) => ({ value, label: value })),
            value: { $bindState: "/section" },
          },
          children: sections,
        },
        files: {
          type: "Table",
          props: {
            columns: [
              { label: "Path" },
              { label: "Added", width: 8 },
              { label: "Removed", width: 8 },
            ],
            rows: ["a", "b", "jobs"].map((value) => ({
              value,
              cells: [value, "+1", "−0"],
            })),
            highlighted: { $bindState: "/file" },
          },
          children: [],
        },
        checks: {
          type: "ScrollArea",
          props: {
            content: Array.from({ length: 40 }, (_, i) => "Check " + i).join(
              "\n",
            ),
            offset: { $bindState: "/offset" },
          },
          children: [],
        },
      },
    }),
  });
  app.press("j");
  assert.equal(app.session.state.file, "b");
  // A terminal can deliver several typed keys in one read.
  assert.equal(
    keys(
      { name: "char", text: "j", event: "press", alone: false },
      app.tui.frame,
    ),
    true,
  );
  assert.equal(app.session.state.file, "jobs");
  app.press("k");
  app.press("k");
  assert.equal(app.session.state.file, "a");
  app.press("l");
  assert.equal(app.session.state.section, "checks");
  app.press("j");
  assert.equal(app.session.state.offset, 1);
  app.press("h");
  assert.equal(app.session.state.section, "files");
  app.press("j");
  assert.equal(app.session.state.file, "b");
});

test("Enter opens the configured breakdown while the review stays open", () => {
  const spec = validate({
    root: "sections",
    elements: {
      sections: {
        type: "Tabs",
        props: { items: [{ value: "notes", label: "Walkthrough" }] },
        children: ["notes"],
      },
      notes: {
        type: "ScrollArea",
        props: { mode: "markdown", content: "Read the workflow." },
        children: [],
      },
    },
  });
  let opens = 0;
  const app = createTestTui({ spec, keys: reviewKeys(() => opens++) });
  app.press("enter");
  assert.equal(opens, 1);
  assert.equal(app.session.outcome, null);
});

test("an agent filters a picker and a person selects the result", () => {
  const spec = validate(
    picker("Pull requests", [
      { value: "42", label: "#42 GitHub checks" },
      { value: "51", label: "#51 Terminal renderer" },
    ]),
  );
  const app = createTestTui({ spec, actions });
  const agent = app.agent({ allow: allowAgent(spec) });
  const filtered = agent.act({
    steps: [{ ref: "filter", action: "type", args: ["renderer"] }],
  });
  assert.equal(filtered.ok, true);
  assert.deepEqual(
    filtered.snapshot.components.find(({ ref }) => ref === "choices").items,
    [{ value: "51", label: "#51 Terminal renderer" }],
  );

  const selected = agent.act({
    steps: [{ ref: "choices", action: "select", args: ["51"] }],
  });
  assert.equal(selected.ok, false);
  assert.equal(app.session.outcome, null);

  app.press("tab");
  app.press("enter");
  assert.equal(app.session.outcome.result, "51");
  assert.equal(app.session.outcome.exitCode, 0);
});

test("the renderer rejects components outside the catalog", () => {
  const spec = picker("Pull requests", [
    { value: "42", label: "#42 GitHub checks" },
  ]);
  spec.elements.choices.type = "Unknown";
  assert.throws(() => validate(spec), /Unknown|type/);
});
