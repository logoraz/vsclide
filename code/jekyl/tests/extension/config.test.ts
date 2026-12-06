import { strict as assert } from "node:assert";
import { test } from "node:test";
import { configSummary, parseConfigReport } from "../../extension/config";

test("parseConfigReport reads what clide reports", () => {
  const report = parseConfigReport({
    path: "/home/locutus/.config/vsclide/config.lisp",
    exists: true,
    problems: [
      { message: "boom", line: 2 },
      { message: "no line" },
      { message: "line zero", line: 0 },
      "not an object",
    ],
  });
  assert.deepEqual(report, {
    path: "/home/locutus/.config/vsclide/config.lisp",
    exists: true,
    problems: [{ message: "boom", line: 2 }],
  });
});

test("parseConfigReport copes with a file that is not there", () => {
  assert.deepEqual(parseConfigReport({ path: null, exists: null }), {
    path: undefined,
    exists: false,
    problems: [],
  });
  assert.equal(parseConfigReport(undefined), undefined);
  assert.equal(parseConfigReport("nonsense"), undefined);
});

test("configSummary names the first problem, and is silent with none", () => {
  const none = { path: "/c.lisp", exists: true, problems: [] };
  assert.equal(configSummary(none), undefined);
  const one = { ...none, problems: [{ message: "boom", line: 2 }] };
  assert.equal(
    configSummary(one),
    "VSCLIDE: config.lisp has 1 problem; the first, on line 2: boom",
  );
  const two = {
    ...none,
    problems: [
      { message: "boom", line: 2 },
      { message: "bang", line: 5 },
    ],
  };
  assert.match(configSummary(two) ?? "", /2 problems; the first, on line 2/);
});

test("parseConfigReport reads the report of the project's file", () => {
  const report = parseConfigReport({
    path: "/home/locutus/.config/vsclide/config.lisp",
    exists: true,
    problems: [],
    project: {
      path: "/work/locutus/.vsclide.lisp",
      exists: true,
      problems: [{ message: "boom", line: 3 }],
      project: null,
    },
  });
  assert.deepEqual(report?.project, {
    path: "/work/locutus/.vsclide.lisp",
    exists: true,
    problems: [{ message: "boom", line: 3 }],
  });
  assert.equal(
    parseConfigReport({ problems: [], project: null })?.project,
    undefined,
  );
});

test("configSummary names the file the report is of", () => {
  const report = {
    path: "/work/locutus/.vsclide.lisp",
    exists: true,
    problems: [{ message: "boom", line: 3 }],
  };
  assert.equal(
    configSummary(report, ".vsclide.lisp"),
    "VSCLIDE: .vsclide.lisp has 1 problem; the first, on line 3: boom",
  );
});
