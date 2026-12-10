import assert from "node:assert/strict";
import { test } from "node:test";
import { createTestTui } from "@json-render/tui";
import { actions, allowAgent, picker, reviewKeys, validate } from "./view.mjs";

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
