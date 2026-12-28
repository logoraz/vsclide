import { strict as assert } from "node:assert";
import { test } from "node:test";
import {
  Stepped,
  collapse,
  columnOf,
  expand,
  expansionAt,
  indentLines,
  listAt,
  unchanged,
} from "../../reader/macrostep";

/** Return the text of TEXT at RANGE. */
function slice(text: string, range?: { start: number; end: number }): string {
  return range ? text.slice(range.start, range.end) : "";
}

/** Return the range of the first FORM in TEXT. */
function find(text: string, form: string) {
  const start = text.indexOf(form);
  return { start, end: start + form.length };
}

test("the list around the cursor is the innermost one", () => {
  const text = "(defun locutus () (when t (list 1 2)))";
  assert.equal(slice(text, listAt(text, text.indexOf("1"))), "(list 1 2)");
  assert.equal(slice(text, listAt(text, text.indexOf("when"))),
    "(when t (list 1 2))");
});

test("a cursor just after the closing parenthesis is inside", () => {
  const text = "(a (b c) d)";
  const end = text.indexOf(")") + 1;
  assert.equal(slice(text, listAt(text, end)), "(b c)");
});

test("a cursor just before the opening parenthesis is inside", () => {
  const text = "(a (b c) d)";
  assert.equal(slice(text, listAt(text, 3)), "(b c)");
});

test("text with no list has no list around the cursor", () => {
  assert.equal(listAt("locutus", 3), undefined);
  assert.equal(listAt("", 0), undefined);
});

test("a quoted list is not a form to expand", () => {
  const text = "'(a b)";
  assert.equal(listAt(text, 3), undefined);
});

test("a list in a backquote template is not a form to expand", () => {
  const text = "(defmacro m (x) `(progn ,x (twice ,x)))";
  assert.equal(listAt(text, text.indexOf("progn")), undefined);
  assert.equal(listAt(text, text.indexOf("twice")), undefined);
});

test("a list in a quoted list is not a form to expand", () => {
  const text = "(f '(a (m 1)))";
  assert.equal(listAt(text, text.indexOf("m 1")), undefined);
});

test("a function quote does not hide the list after it", () => {
  const text = "(f #'(lambda (x) x))";
  assert.equal(slice(text, listAt(text, text.indexOf("lambda"))),
    "(lambda (x) x)");
});

test("a form beside a template is still a form", () => {
  const text = "(defmacro m (x) `(progn ,x)) (when t 1)";
  assert.equal(slice(text, listAt(text, text.indexOf("when"))),
    "(when t 1)");
});

test("lines after the first are indented to the form's column", () => {
  assert.equal(indentLines("(a\n  b)", 4), "(a\n      b)");
  assert.equal(indentLines("(a b)", 4), "(a b)");
});

test("the column counts from the start of the line", () => {
  assert.equal(columnOf("ab\n  (x)", 5), 2);
  assert.equal(columnOf("(x)", 0), 0);
});

test("a form is unchanged when only case and space differ", () => {
  assert.ok(unchanged("(list 1  2)", "(LIST 1\n 2)"));
  assert.ok(!unchanged("(when t 1)", "(IF T (PROGN 1))"));
});

const START: Stepped = { text: "(a (m 1) (n 2))", expansions: [] };

test("expanding replaces the form and notes it", () => {
  const next = expand(START, find(START.text, "(m 1)"), "(progn 1)");
  assert.equal(next.text, "(a (progn 1) (n 2))");
  assert.deepEqual(next.expansions, [
    { start: 3, end: 12, original: "(m 1)", inner: [] },
  ]);
});

test("expansions after the new one move with it", () => {
  const first = expand(START, find(START.text, "(n 2)"), "(progn 2 2)");
  const second = expand(first, find(first.text, "(m 1)"), "(progn 1)");
  assert.equal(second.text, "(a (progn 1) (progn 2 2))");
  assert.deepEqual(
    second.expansions.map((e) => [e.start, e.end, e.original]),
    [[3, 12, "(m 1)"], [13, 24, "(n 2)"]],
  );
});

test("a form in an expansion is expanded in turn", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn (k 1))");
  const second = expand(first, find(first.text, "(k 1)"), "(list 1)");
  assert.equal(second.text, "(a (progn (list 1)) (n 2))");
  const outer = second.expansions.find((e) => e.original === "(m 1)");
  const inner = second.expansions.find((e) => e.original === "(k 1)");
  assert.equal(slice(second.text, outer), "(progn (list 1))");
  assert.equal(slice(second.text, inner), "(list 1)");
});

test("collapsing the innermost expansion first undoes one step", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn (k 1))");
  const second = expand(first, find(first.text, "(k 1)"), "(list 1)");
  const back = collapse(second, second.text.indexOf("list"));
  assert.equal(back?.text, "(a (progn (k 1)) (n 2))");
  assert.equal(back?.expansions.length, 1);
  const again = collapse(back!, back!.text.indexOf("progn"));
  assert.equal(again?.text, START.text);
  assert.deepEqual(again?.expansions, []);
});

test("collapsing the outer expansion takes the inner one with it", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn (k 1))");
  const second = expand(first, find(first.text, "(k 1)"), "(list 1)");
  const back = collapse(second, second.text.indexOf("progn"));
  assert.equal(back?.text, START.text);
  assert.deepEqual(back?.expansions, []);
});

test("an expansion made around another gives it back on collapse", () => {
  const text = "(a (m (k 1)) b)";
  const first = expand(
    { text, expansions: [] },
    find(text, "(k 1)"),
    "(list 1)",
  );
  assert.equal(first.text, "(a (m (list 1)) b)");
  const second = expand(first, find(first.text, "(m (list 1))"),
    "(progn (list 1))");
  assert.equal(second.text, "(a (progn (list 1)) b)");
  assert.equal(second.expansions.length, 1);
  const back = collapse(second, second.text.indexOf("progn"));
  assert.equal(back?.text, "(a (m (list 1)) b)");
  assert.equal(back?.expansions.length, 1);
  const last = collapse(back!, back!.text.indexOf("list"));
  assert.equal(last?.text, text);
});

test("collapsing one expansion moves the ones after it", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn 1 1 1)");
  const second = expand(first, find(first.text, "(n 2)"), "(progn 2)");
  const back = collapse(second, second.text.indexOf("progn 1"));
  assert.equal(back?.text, "(a (m 1) (progn 2))");
  assert.deepEqual(
    back?.expansions.map((e) => [e.start, e.end, e.original]),
    [[9, 18, "(n 2)"]],
  );
});

test("an expansion around another is shrunk with it", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn (k 1))");
  const second = expand(first, find(first.text, "(k 1)"), "(list 1)");
  const back = collapse(second, second.text.indexOf("list"));
  const outer = back?.expansions[0];
  assert.equal(slice(back!.text, outer), "(progn (k 1))");
});

test("no expansion around the cursor means nothing to collapse", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(progn 1)");
  assert.equal(expansionAt(first, 1), undefined);
  assert.equal(collapse(first, 1), undefined);
});

test("expanding the same form again nests the first expansion", () => {
  const first = expand(START, find(START.text, "(m 1)"), "(m2 1)");
  const second = expand(first, find(first.text, "(m2 1)"), "(progn 1)");
  assert.equal(second.expansions.length, 1);
  const back = collapse(second, second.text.indexOf("progn"));
  assert.equal(back?.text, "(a (m2 1) (n 2))");
  assert.equal(back?.expansions.length, 1);
});
