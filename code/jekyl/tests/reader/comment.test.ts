import { strict as assert } from "node:assert";
import { test } from "node:test";
import { blockEnd, lastLine } from "../../reader/comment";

test("one line leaves the cursor at the start of it", () => {
  assert.equal(lastLine({ startLine: 6, endLine: 6, endCharacter: 4 }), 6);
});

test("a block of lines leaves it at the start of the last one", () => {
  assert.equal(lastLine({ startLine: 2, endLine: 5, endCharacter: 7 }), 5);
});

test("a selection ending in column 0 leaves its last line out", () => {
  assert.equal(lastLine({ startLine: 2, endLine: 5, endCharacter: 0 }), 4);
});

test("a line and its newline count as the one line", () => {
  assert.equal(lastLine({ startLine: 3, endLine: 4, endCharacter: 0 }), 3);
});

test("commenting a block puts the cursor after the closing |#", () => {
  const before = "(a)\n(b)\n";
  const after = "#| (a)\n(b)\n |#";
  assert.equal(blockEnd(before.length, before, after), after.length);
});

test("uncommenting puts it at the end of what was commented", () => {
  const before = "#| (a)\n(b)\n |#";
  const after = "(a)\n(b)\n";
  assert.equal(blockEnd(before.length, before, after), after.length);
});
