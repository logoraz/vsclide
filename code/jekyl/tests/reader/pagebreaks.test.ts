import { strict as assert } from "node:assert";
import { test } from "node:test";
import { pageBreakLines } from "../../reader/pagebreaks";

test("a line that begins with a form feed is a page break", () => {
  assert.deepEqual(pageBreakLines("a\n\fb\n\n\f\nc"), [1, 3]);
  assert.deepEqual(pageBreakLines("\f"), [0]);
  assert.deepEqual(pageBreakLines("\f\n\f"), [0, 1]);
});

test("a form feed inside a line is no page break", () => {
  assert.deepEqual(pageBreakLines("a\fb\n(c \f)"), []);
  assert.deepEqual(pageBreakLines(""), []);
  assert.deepEqual(pageBreakLines("a\r\n\f\r\nb"), [1]);
});
