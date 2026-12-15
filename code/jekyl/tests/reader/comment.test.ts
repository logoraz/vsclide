import { strict as assert } from "node:assert";
import { test } from "node:test";
import { landing } from "../../reader/comment";

test("one line leaves the cursor at the start of it", () => {
  assert.deepEqual(landing({ startLine: 6, endLine: 6, endCharacter: 4 }), {
    line: 6,
    end: false,
  });
});

test("a block leaves it at the end of the last line", () => {
  assert.deepEqual(landing({ startLine: 2, endLine: 5, endCharacter: 7 }), {
    line: 5,
    end: true,
  });
});

test("a selection ending in column 0 leaves its last line out", () => {
  assert.deepEqual(landing({ startLine: 2, endLine: 5, endCharacter: 0 }), {
    line: 4,
    end: true,
  });
});

test("a line and its newline count as the one line", () => {
  assert.deepEqual(landing({ startLine: 3, endLine: 4, endCharacter: 0 }), {
    line: 3,
    end: false,
  });
});
