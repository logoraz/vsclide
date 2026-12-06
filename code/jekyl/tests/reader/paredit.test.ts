import { strict as assert } from "node:assert";
import { test } from "node:test";
import {
  OPERATIONS,
  applyEdits,
  commandOf,
  isLocal,
  localEdit,
  parseOutcome,
} from "../../reader/paredit";

/**
 * Do OPERATION on TEXT, whose cursor is ^ or whose selection is inside
 * { and }. Return the text after it, marked the same way, or "refused".
 */
function edit(operation: string, marked: string): string {
  const cursor = marked.indexOf("^");
  const open = marked.indexOf("{");
  const close = marked.indexOf("}");
  const text = marked.replace(/[\^{}]/g, "");
  const start = cursor >= 0 ? cursor : open;
  const end = cursor >= 0 ? cursor : close - 1;
  const outcome = localEdit(text, operation, start, end);
  if (!outcome.ok) return "refused";
  const out = applyEdits(text, outcome.edits);
  return outcome.start === outcome.end
    ? out.slice(0, outcome.start) + "^" + out.slice(outcome.start)
    : out.slice(0, outcome.start) +
        "{" +
        out.slice(outcome.start, outcome.end) +
        "}" +
        out.slice(outcome.end);
}

/** Check that OPERATION turns FROM into TO. */
function is(operation: string, from: string, to: string): void {
  assert.equal(edit(operation, from), to, `${operation} ${from}`);
}

test("commands are named for their operations", () => {
  assert.equal(commandOf("slurp-forward"), "vsclide.pareditSlurpForward");
  assert.equal(commandOf("kill-sexp"), "vsclide.pareditKillSexp");
  assert.equal(OPERATIONS.length, 25);
  assert.equal(new Set(OPERATIONS).size, 25);
});

test("replies of clide are read, others are not", () => {
  assert.deepEqual(
    parseOutcome({
      ok: true,
      edits: [{ start: 1, end: 2, text: "x" }],
      start: 3,
      end: 3,
    }),
    { ok: true, edits: [{ start: 1, end: 2, text: "x" }], start: 3, end: 3 },
  );
  assert.deepEqual(parseOutcome({ ok: false, reason: "no" }), {
    ok: false,
    reason: "no",
  });
  assert.equal(parseOutcome({ ok: true, edits: [{ start: 1 }] }), undefined);
  assert.equal(parseOutcome(null), undefined);
  assert.equal(parseOutcome("ok"), undefined);
});

test("what needs clide is not done here", () => {
  for (const operation of ["join", "split", "transpose", "kill-line"]) {
    assert.equal(isLocal(operation), false, operation);
    assert.equal(edit(operation, "(a ^b)"), "refused");
  }
  assert.equal(isLocal("slurp-forward"), true);
});

test("the cursor moves over forms", () => {
  is("forward-sexp", "(a ^b c)", "(a b^ c)");
  is("forward-sexp", "(a ^(b c) d)", "(a (b c)^ d)");
  is("forward-sexp", '(a ^"b ) c" d)', '(a "b ) c"^ d)');
  is("forward-sexp", "(a ^#\\) b)", "(a #\\)^ b)");
  is("forward-sexp", "(a ^#| note |# b)", "(a #| note |# b^)");
  is("forward-sexp", "(a ^#(1 2) b)", "(a #(1 2)^ b)");
  is("forward-sexp", "(a b^)", "refused");
  is("backward-sexp", "(a b^ c)", "(a ^b c)");
  is("backward-sexp", "'(a b)^", "^'(a b)");
  is("backward-sexp", "(a b^c d)", "(a ^bc d)");
});

test("the cursor moves across brackets", () => {
  is("forward-up", "(a (b ^c) d)", "(a (b c)^ d)");
  is("backward-up", "(a (b ^c) d)", "(a ^(b c) d)");
  is("forward-up", "^x", "refused");
  is("forward-down", "(a ^(b c) d)", "(a (^b c) d)");
  is("forward-down", "(a ^#(1 2) b)", "(a #(^1 2) b)");
  is("backward-down", "(a (b c)^ d)", "(a (b c^) d)");
});

test("a selection grows to the form and the list around it", () => {
  is("expand-selection", "(a ^b c)", "(a {b} c)");
  is("expand-selection", "(a {b} c)", "({a b c})");
  is("expand-selection", "(a ^ b)", "({a  b})");
  is("expand-selection", "x^", "{x}");
});

test("slurping takes in the form beside the list", () => {
  is("slurp-forward", "(a ^b) c d", "(a ^b c) d");
  is("slurp-forward", "(^) foo", "(^foo)");
  is("slurp-forward", "(a ^b)c", "(a ^b c)");
  is("slurp-forward", "'(a ^b) c", "'(a ^b c)");
  is("slurp-forward", "(a ^b", "refused");
  is("slurp-forward", "(a ^b)", "refused");
  is("slurp-backward", "x'(a ^b)", "'(x a ^b)");
  is("slurp-backward", "x (a ^b)", "(x a ^b)");
  is("slurp-backward", "(a ^b)", "refused");
});

test("barfing gives out the form at the end", () => {
  is("barf-forward", "(a b ^c)", "(a b) ^c");
  is("barf-forward", "(a ^b)", "(a) ^b");
  is("barf-forward", "(^a)", "(^) a");
  is("barf-forward", "(^)", "refused");
  is("barf-backward", "(^a)", "^a ()");
  is("barf-backward", "(a ^b)", "a (^b)");
  is("barf-backward", "'(a ^b)", "a '(^b)");
});

test("splicing and raising take brackets away", () => {
  is("splice", "(a (b ^c d) e)", "(a b ^c d e)");
  is("splice", "(a #(1 ^2) b)", "(a 1 ^2 b)");
  is("splice", "(^a", "^a");
  is("splice", "^(a b)", "refused");
  is("raise", "(a (b ^c d) e)", "(a ^c e)");
  is("raise", "'(a ^b)", "'^b");
  is("raise", "^", "refused");
});

test("wrapping puts a form or a selection in brackets", () => {
  is("wrap-round", "(a ^b c)", "(a (^b) c)");
  is("wrap-round", "(a {b c} d)", "(a (^b c) d)");
  is("wrap-round", "(a '^b c)", "(a (^'b) c)");
  is("wrap-square", "(a ^b c)", "(a [^b] c)");
  is("wrap-round", "(a {b (c} d)", "refused");
  is("wrap-round", '(a "x^y")', "refused");
  is("wrap-round", "^", "(^)");
});

test("killing takes a form, or the rest of one", () => {
  is("kill-sexp", "(a ^b c)", "(a ^ c)");
  is("kill-sexp", "(a b^cd e)", "(a b^ e)");
  is("kill-sexp", "(a b^)", "refused");
  is("backward-kill-sexp", "(a b^ c)", "(a ^ c)");
  is("backward-kill-sexp", "(a bc^d e)", "(a ^d e)");
});

test("delete moves over brackets and removes an empty pair", () => {
  is("backward-delete", "(a (b)^ c)", "(a (b^) c)");
  is("backward-delete", "(a (^b) c)", "(a ^(b) c)");
  is("backward-delete", "(a (^) c)", "(a ^ c)");
  is("backward-delete", '(a "b"^ c)', '(a "b^" c)');
  is("backward-delete", '(a ""^ c)', '(a "^" c)');
  is("backward-delete", "(a #\\(^ b)", "(a ^ b)");
  is("backward-delete", "(a bc^ d)", "refused");
  is("backward-delete", "(a {b} c)", "refused");
  is("forward-delete", "(a ^(b) c)", "(a (^b) c)");
  is("forward-delete", "(a (b^) c)", "(a (b)^ c)");
  is("forward-delete", "(a ^() c)", "(a ^ c)");
  is("forward-delete", "(a ^bc d)", "refused");
});

test("unbalanced text is still worked on", () => {
  is("forward-sexp", "(a ^b c", "(a b^ c");
  is("kill-sexp", "(a ^b c", "(a ^ c");
  is("backward-up", "(a (b ^c", "(a ^(b c");
  is("forward-sexp", "x) ^y", "x) y^");
});

test("strings and comments are no place for structure", () => {
  is("forward-sexp", '(a "b^c" d)', "refused");
  is("splice", "(a ; b^c\n d)", "refused");
  is("raise", '(a "b^c")', "refused");
});

test("offsets count UTF-16 code units", () => {
  const outcome = localEdit("(😀 b) c", "slurp-forward", 4, 4);
  assert.ok(outcome.ok);
  assert.deepEqual(outcome.edits, [
    { start: 5, end: 6, text: "" },
    { start: 8, end: 8, text: ")" },
  ]);
  is("forward-sexp", "(a ^😀b c)", "(a 😀b^ c)");
});
