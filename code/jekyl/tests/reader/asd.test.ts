import { strict as assert } from "node:assert";
import { test } from "node:test";
import { systemsIn } from "../../reader/asd";

test("a keyword system name is found", () => {
  assert.deepEqual(systemsIn("(asdf:defsystem :locutus :depends-on ())"),
    ["locutus"]);
});

test("an uninterned and a string name are found", () => {
  const text = '(defsystem #:locutus-a)\n(defsystem "locutus-b")';
  assert.deepEqual(systemsIn(text), ["locutus-a", "locutus-b"]);
});

test("a system with a slash in its name is found", () => {
  assert.deepEqual(
    systemsIn("(asdf:defsystem :locutus)\n(asdf:defsystem :locutus/tests)"),
    ["locutus", "locutus/tests"],
  );
});

test("the package prefix may be any", () => {
  assert.deepEqual(systemsIn("(asdf/defsystem:defsystem :locutus)"),
    ["locutus"]);
});

test("a defsystem in a comment is not a system", () => {
  const text =
    ";; (defsystem :old)\n#| (defsystem :older) |#\n(defsystem :new)";
  assert.deepEqual(systemsIn(text), ["new"]);
});

test("names are lower case and not repeated", () => {
  assert.deepEqual(systemsIn("(defsystem :Locutus)\n(defsystem :locutus)"),
    ["locutus"]);
});

test("text with no defsystem has no systems", () => {
  assert.deepEqual(systemsIn("(defun locutus ())"), []);
  assert.deepEqual(systemsIn(""), []);
});
