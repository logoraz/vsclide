/*
 * Structural editing, the part that needs no Lisp. clide's reader does
 * the real work (reader/paredit.lisp, the document/paredit request);
 * this is what the editor can still do when clide is not running: move
 * over forms, slurp, barf, splice, raise, wrap, kill and keep brackets
 * safe to delete. It knows where forms start and end and nothing about
 * what they mean, as forms.ts does, and it copes with unbalanced text.
 * The operations that need a careful reader (join, split, transpose,
 * kill-line, the splice-killing pair) wait for clide.
 *
 * Offsets are UTF-16 code units, as the editor counts them, END exclusive.
 */

import { blockEnd, isSpace, stringEnd } from "./indent-text";

/** One change: the text from START to END is replaced by TEXT. */
export interface Edit {
  start: number;
  end: number;
  text: string;
}

/** What an operation comes to: the edits and the selection after them. */
export type Outcome =
  | { ok: true; edits: Edit[]; start: number; end: number }
  | { ok: false; reason: string };

/** The operations, named as clide names them. */
export const OPERATIONS = [
  "forward-sexp",
  "backward-sexp",
  "forward-up",
  "backward-up",
  "forward-down",
  "backward-down",
  "expand-selection",
  "slurp-forward",
  "slurp-backward",
  "barf-forward",
  "barf-backward",
  "splice",
  "splice-killing-backward",
  "splice-killing-forward",
  "raise",
  "wrap-round",
  "wrap-square",
  "kill-sexp",
  "backward-kill-sexp",
  "kill-line",
  "join",
  "split",
  "transpose",
  "backward-delete",
  "forward-delete",
] as const;

/** The name of an operation. */
export type Operation = (typeof OPERATIONS)[number];

/** The operations that only move the cursor or the selection. */
export const MOVES: ReadonlySet<string> = new Set([
  "forward-sexp",
  "backward-sexp",
  "forward-up",
  "backward-up",
  "forward-down",
  "backward-down",
  "expand-selection",
]);

/** The two that stand in for Backspace and Delete. */
export const DELETES: ReadonlySet<string> = new Set([
  "backward-delete",
  "forward-delete",
]);

/** The reason of a refusal that says: delete as the editor would. */
export const PLAIN = "plain text";

/** Return the name of the command that runs OPERATION. */
export function commandOf(operation: string): string {
  const words = operation
    .split("-")
    .map((word) => word[0].toUpperCase() + word.slice(1));
  return `vsclide.paredit${words.join("")}`;
}

/** Return true when VALUE is a list of edits. */
function isEdits(value: unknown): value is Edit[] {
  return (
    Array.isArray(value) &&
    value.every(
      (e) =>
        typeof e === "object" &&
        e !== null &&
        Number.isInteger((e as Edit).start) &&
        Number.isInteger((e as Edit).end) &&
        typeof (e as Edit).text === "string",
    )
  );
}

/**
 * Return the outcome clide's document/paredit reply VALUE says, or
 * undefined when it is not shaped like one.
 */
export function parseOutcome(value: unknown): Outcome | undefined {
  if (typeof value !== "object" || value === null) return undefined;
  const reply = value as Record<string, unknown>;
  if (reply.ok === false) {
    return {
      ok: false,
      reason: typeof reply.reason === "string" ? reply.reason : "refused",
    };
  }
  if (
    reply.ok === true &&
    isEdits(reply.edits) &&
    Number.isInteger(reply.start) &&
    Number.isInteger(reply.end)
  ) {
    return {
      ok: true,
      edits: reply.edits,
      start: reply.start as number,
      end: reply.end as number,
    };
  }
  return undefined;
}

/** Return TEXT with EDITS made; they are in order and apart. */
export function applyEdits(text: string, edits: readonly Edit[]): string {
  let out = "";
  let at = 0;
  for (const edit of edits) {
    out += text.slice(at, edit.start) + edit.text;
    at = edit.end;
  }
  return out + text.slice(at);
}

// The forms.

/** A part of the text: a list, a string, an atom or a comment. */
interface Form {
  kind: "list" | "string" | "atom" | "comment";
  /** Where it starts, with the quote or # characters before it. */
  start: number;
  /** For a list or a string, where its bracket or quote is. */
  open: number;
  end: number;
  /** True when a list or string has its closing mark; a block comment. */
  closed: boolean;
  children: Form[];
}

/** Return the offset of the closing bracket of LIST, or its end. */
function closer(list: Form): number {
  return list.closed ? list.end - 1 : list.end;
}

/** Return the forms of FORMS that are no comments. */
function elements(forms: readonly Form[]): Form[] {
  return forms.filter((f) => f.kind !== "comment");
}

/** The characters that end a token, besides whitespace. */
const BREAKS = new Set(["(", ")", '"', ";", "`", ",", "'"]);

/** Return the end of the token from I; a |symbol| may hold any of them. */
function tokenEnd(text: string, i: number): number {
  let j = i;
  while (j < text.length && !isSpace(text[j]) && !BREAKS.has(text[j])) {
    if (text[j] === "|") {
      const close = text.indexOf("|", j + 1);
      j = close < 0 ? text.length : close + 1;
    } else {
      j += text[j] === "\\" ? 2 : 1;
    }
  }
  return Math.min(Math.max(j, i + 1), text.length);
}

/** Return true when CHAR is a decimal digit. */
function isDigit(char: string | undefined): boolean {
  return char !== undefined && char >= "0" && char <= "9";
}

/**
 * Return the forms of TEXT, as a tree. Unclosed lists and strings run to
 * the end of the text, and a stray closing bracket is a comment.
 */
function scan(text: string): Form[] {
  const roots: Form[] = [];
  const stack: Form[] = [];
  const length = text.length;
  let prefix = -1;
  let i = 0;
  const add = (form: Form): void => {
    (stack.length ? stack[stack.length - 1].children : roots).push(form);
    prefix = -1;
  };
  const leaf = (
    kind: Form["kind"],
    at: number,
    end: number,
    closed = true,
  ): void =>
    add({
      kind,
      start: prefix >= 0 ? prefix : at,
      open: at,
      end,
      closed,
      children: [],
    });
  const quote = (to: number): void => {
    if (prefix < 0) prefix = i;
    i = to;
  };
  while (i < length) {
    const c = text[i];
    if (isSpace(c)) {
      prefix = -1;
      i++;
    } else if (c === ";") {
      const line = text.indexOf("\n", i);
      const end = line < 0 ? length : line;
      prefix = -1;
      leaf("comment", i, end, false);
      i = end;
    } else if (c === "'" || c === "`") {
      quote(i + 1);
    } else if (c === ",") {
      quote(text[i + 1] === "@" ? i + 2 : i + 1);
    } else if (c === '"') {
      const end = stringEnd(text, i, length);
      leaf("string", i, end < 0 ? length : end, end >= 0);
      i = end < 0 ? length : end;
    } else if (c === "(") {
      const list: Form = {
        kind: "list",
        start: prefix >= 0 ? prefix : i,
        open: i,
        end: length,
        closed: false,
        children: [],
      };
      add(list);
      stack.push(list);
      i++;
    } else if (c === ")") {
      const list = stack.pop();
      if (list) {
        list.end = i + 1;
        list.closed = true;
      } else {
        leaf("comment", i, i + 1);
      }
      i++;
    } else if (c === "#") {
      i = dispatch(text, i, quote, leaf);
    } else {
      const end = tokenEnd(text, i);
      leaf("atom", i, end);
      i = end;
    }
  }
  return roots;
}

/**
 * Handle the # at I of TEXT: add what it starts with LEAF, or QUOTE it
 * when a form follows that it belongs to. Return the offset after it.
 */
function dispatch(
  text: string,
  i: number,
  quote: (to: number) => void,
  leaf: (kind: Form["kind"], at: number, end: number, closed?: boolean) => void,
): number {
  const length = text.length;
  const next = text[i + 1];
  if (next === "|") {
    const end = blockEnd(text, i, length);
    leaf("comment", i, end < 0 ? length : end, end >= 0);
    return end < 0 ? length : end;
  }
  if (next === "\\") {
    let end = Math.min(i + 3, length);
    while (end < length && !isSpace(text[end]) && !BREAKS.has(text[end])) {
      end++;
    }
    leaf("atom", i, end);
    return end;
  }
  if (next === "'" || next === ".") {
    quote(i + 2);
    return i + 2;
  }
  if ((next === "+" || next === "-") && text[i + 2] === "(") {
    quote(i + 2);
    return i + 2;
  }
  let j = i + 1;
  while (isDigit(text[j])) j++;
  const letter = text[j] !== undefined && "aAcCsS".includes(text[j]);
  if (text[j] === "=" || (letter && text[j + 1] === "(")) {
    quote(j + 1);
    return j + 1;
  }
  if (text[j] === "(") {
    quote(j);
    return j;
  }
  const end = tokenEnd(text, i);
  leaf("atom", i, end);
  return end;
}

// Where the cursor is.

/** The lists and forms around an offset. */
interface Place {
  /** The innermost list holding it. */
  container?: Form;
  /** The forms of that list, or the top-level forms. */
  siblings: Form[];
  /** The forms that hold the container. */
  outer: Form[];
  /** The string or comment it is inside. */
  inside?: Form;
}

/** Return true when POS is inside the string or comment FORM. */
function within(form: Form, pos: number): boolean {
  const open = form.open < pos;
  return open && (pos < form.end || (pos === form.end && !form.closed));
}

/** Return where POS is among ROOTS. */
function placeAt(roots: Form[], pos: number): Place {
  let siblings = roots;
  let outer = roots;
  let container: Form | undefined;
  for (;;) {
    const list = siblings.find(
      (f) => f.kind === "list" && f.open < pos && pos <= closer(f),
    );
    if (list) {
      outer = siblings;
      siblings = list.children;
      container = list;
      continue;
    }
    const inside = siblings.find(
      (f) => (f.kind === "string" || f.kind === "comment") && within(f, pos),
    );
    return { container, siblings, outer, inside };
  }
}

// The operations.

/** What an operation works on. */
interface Context {
  text: string;
  roots: Form[];
  from: number;
  to: number;
  place: Place;
}

/** Raised, by REFUSE, to end an operation. */
class Refusal extends Error {}

/** End the operation: it cannot be done, because REASON. */
function refuse(reason: string): never {
  throw new Refusal(reason);
}

/** Return the outcome of a change of the selection alone. */
function move(start: number, end = start): Outcome {
  return { ok: true, edits: [], start, end };
}

/**
 * Return where the old offset POS goes when EDITS are made: an offset
 * inside a change goes to its start, and one at a bare insertion stays
 * before it.
 */
function carry(pos: number, edits: readonly Edit[]): number {
  let shift = 0;
  for (const e of edits) {
    if (e.start < pos && pos < e.end) return e.start + shift;
    if (e.end <= pos && !(e.start === e.end && e.start === pos)) {
      shift += e.text.length - (e.end - e.start);
    }
  }
  return pos + shift;
}

/** Return the outcome of EDITS that keep the selection of CTX in place. */
function keep(ctx: Context, edits: Edit[]): Outcome {
  const sorted = [...edits].sort((a, b) => a.start - b.start || a.end - b.end);
  for (let k = 1; k < sorted.length; k++) {
    if (sorted[k].start < sorted[k - 1].end) refuse("the edits overlap");
  }
  return {
    ok: true,
    edits: sorted,
    start: carry(ctx.from, sorted),
    end: carry(ctx.to, sorted),
  };
}

/** Return the outcome of EDITS that leave the cursor at AT, new offsets. */
function leave(edits: Edit[], at: number, end = at): Outcome {
  const sorted = [...edits].sort((a, b) => a.start - b.start || a.end - b.end);
  return { ok: true, edits: sorted, start: at, end };
}

/** Return the replacement of the text from START to END by TEXT. */
function put(start: number, end: number, text: string): Edit {
  return { start, end, text };
}

/** Return the container of CTX, which must be closed, or refuse. */
function closedList(ctx: Context): Form {
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  if (!list.closed) refuse("the list is not closed");
  return list;
}

/** Refuse when the cursor is in a string or a comment. */
function needCode(ctx: Context): void {
  if (ctx.place.inside) refuse("the cursor is in a string or a comment");
}

/** Return the form the cursor is on or at, among its siblings. */
function formAt(ctx: Context): Form | undefined {
  const forms = elements(ctx.place.siblings);
  const pos = ctx.from;
  return (
    forms.find((f) => f.start <= pos && pos < f.end) ??
    forms.find((f) => f.end === pos) ??
    forms.find((f) => f.start >= pos)
  );
}

/** Return the atom the cursor is in the middle of, if it is. */
function atomAround(ctx: Context): Form | undefined {
  return elements(ctx.place.siblings).find(
    (f) => f.kind === "atom" && f.start < ctx.from && ctx.from < f.end,
  );
}

/** Return true when TEXT holds no whitespace. */
function tight(text: string): boolean {
  return !/\s/.test(text);
}

/** Return true when TEXT is only whitespace. */
function blank(text: string): boolean {
  return /^\s*$/.test(text);
}

type Operate = (ctx: Context) => Outcome;

function forwardSexp(ctx: Context): Outcome {
  needCode(ctx);
  const atom = atomAround(ctx);
  if (atom) return move(atom.end);
  const next = elements(ctx.place.siblings).find((f) => f.start >= ctx.from);
  if (!next) refuse("no form after the cursor");
  return move(next.end);
}

function backwardSexp(ctx: Context): Outcome {
  needCode(ctx);
  const atom = atomAround(ctx);
  if (atom) return move(atom.start);
  const forms = elements(ctx.place.siblings).filter((f) => f.end <= ctx.from);
  const previous = forms[forms.length - 1];
  if (!previous) refuse("no form before the cursor");
  return move(previous.start);
}

function forwardUp(ctx: Context): Outcome {
  needCode(ctx);
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  return move(list.end);
}

function backwardUp(ctx: Context): Outcome {
  needCode(ctx);
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  return move(list.start);
}

function forwardDown(ctx: Context): Outcome {
  needCode(ctx);
  const list = elements(ctx.place.siblings).find(
    (f) => f.kind === "list" && f.start >= ctx.from,
  );
  if (!list) refuse("no list after the cursor");
  return move(list.open + 1);
}

function backwardDown(ctx: Context): Outcome {
  needCode(ctx);
  const lists = elements(ctx.place.siblings).filter(
    (f) => f.kind === "list" && f.end <= ctx.from,
  );
  const list = lists[lists.length - 1];
  if (!list) refuse("no list before the cursor");
  return move(closer(list));
}

/** Add to RANGES the range of FORMS and all inside them. */
function collect(forms: Form[], ranges: [number, number][]): void {
  for (const f of forms) {
    if (f.kind === "comment") continue;
    ranges.push([f.start, f.end]);
    if (f.kind === "list") {
      ranges.push([f.open + 1, closer(f)]);
      collect(f.children, ranges);
    } else if (f.kind === "string") {
      ranges.push([f.open + 1, f.closed ? f.end - 1 : f.end]);
    }
  }
}

function expandSelection(ctx: Context): Outcome {
  const ranges: [number, number][] = [];
  collect(ctx.roots, ranges);
  let best: [number, number] | undefined;
  for (const range of ranges) {
    const [a, b] = range;
    const covers = a <= ctx.from && ctx.to <= b;
    const bigger = a < ctx.from || ctx.to < b;
    if (covers && bigger && (!best || b - a < best[1] - best[0])) best = range;
  }
  if (!best) refuse("nothing to select");
  return move(best[0], best[1]);
}

function slurpForward(ctx: Context): Outcome {
  needCode(ctx);
  const list = closedList(ctx);
  const next = elements(ctx.place.outer).find((f) => f.start >= list.end);
  if (!next) refuse("no form to slurp");
  const at = list.end - 1;
  const gap = ctx.text.slice(list.end, next.start);
  const empty = elements(list.children).length === 0;
  const drop = empty
    ? put(at, next.start, "")
    : put(at, at + 1, tight(gap) ? " " : "");
  return keep(ctx, [drop, put(next.end, next.end, ")")]);
}

function slurpBackward(ctx: Context): Outcome {
  needCode(ctx);
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  const before = elements(ctx.place.outer).filter((f) => f.end <= list.start);
  const previous = before[before.length - 1];
  if (!previous) refuse("no form to slurp");
  const opening = ctx.text.slice(list.start, list.open + 1);
  const gap = ctx.text.slice(previous.end, list.start);
  const empty = elements(list.children).length === 0;
  const drop = empty
    ? put(previous.end, list.open + 1, "")
    : put(list.start, list.open + 1, tight(gap) ? " " : "");
  return keep(ctx, [put(previous.start, previous.start, opening), drop]);
}

function barfForward(ctx: Context): Outcome {
  needCode(ctx);
  const list = closedList(ctx);
  const forms = elements(list.children);
  const last = forms[forms.length - 1];
  if (!last) refuse("nothing to barf");
  const at = forms.length > 1 ? forms[forms.length - 2].end : list.open + 1;
  const gap = ctx.text.slice(at, last.start);
  return keep(ctx, [
    put(at, at, tight(gap) ? ") " : ")"),
    put(list.end - 1, list.end, ""),
  ]);
}

function barfBackward(ctx: Context): Outcome {
  needCode(ctx);
  const list = closedList(ctx);
  const forms = elements(list.children);
  const first = forms[0];
  if (!first) refuse("nothing to barf");
  const opening = ctx.text.slice(list.start, list.open + 1);
  const stop = forms.length > 1 ? forms[1].start : closer(list);
  const gap = ctx.text.slice(first.end, stop);
  const shift = blank(gap)
    ? put(first.end, stop, ` ${opening}`)
    : put(first.end, first.end, ` ${opening}`);
  return keep(ctx, [put(list.start, list.open + 1, ""), shift]);
}

function splice(ctx: Context): Outcome {
  needCode(ctx);
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  const edits = [put(list.start, list.open + 1, "")];
  if (list.closed) edits.push(put(list.end - 1, list.end, ""));
  return keep(ctx, edits);
}

function raise(ctx: Context): Outcome {
  needCode(ctx);
  const list = ctx.place.container;
  if (!list) refuse("the cursor is not in a list");
  const form = formAt(ctx);
  if (!form) refuse("no form to raise");
  const quoted = /^['`,@]*$/.test(ctx.text.slice(list.start, list.open));
  const at = quoted ? list.open : list.start;
  return leave([put(at, list.end, ctx.text.slice(form.start, form.end))], at);
}

/** Return true when TEXT has its lists and strings closed, none too many. */
function balanced(text: string): boolean {
  const roots = scan(text);
  const stray = roots.some(
    (f) => f.kind === "comment" && text[f.start] === ")",
  );
  const open = (forms: Form[]): boolean =>
    forms.some(
      (f) =>
        (f.kind === "list" || f.kind === "string") &&
        (!f.closed || open(f.children)),
    );
  return !stray && !open(roots);
}

/** Return the operation that wraps a form in OPENING and CLOSING. */
function wrapIn(opening: string, closing: string): Operate {
  return (ctx) => {
    needCode(ctx);
    const after = ctx.from + opening.length;
    if (ctx.from !== ctx.to) {
      if (!balanced(ctx.text.slice(ctx.from, ctx.to))) {
        refuse("the selection is not balanced");
      }
      return leave(
        [put(ctx.from, ctx.from, opening), put(ctx.to, ctx.to, closing)],
        after,
      );
    }
    const form = formAt(ctx);
    if (!form || form.start > ctx.from) {
      return leave([put(ctx.from, ctx.from, opening + closing)], after);
    }
    return leave(
      [put(form.start, form.start, opening), put(form.end, form.end, closing)],
      form.start + opening.length,
    );
  };
}

function killSexp(ctx: Context): Outcome {
  needCode(ctx);
  const atom = atomAround(ctx);
  if (atom) return leave([put(ctx.from, atom.end, "")], ctx.from);
  const next = elements(ctx.place.siblings).find((f) => f.start >= ctx.from);
  if (!next) refuse("no form after the cursor");
  return leave([put(next.start, next.end, "")], next.start);
}

function backwardKillSexp(ctx: Context): Outcome {
  needCode(ctx);
  const atom = atomAround(ctx);
  if (atom) return leave([put(atom.start, ctx.from, "")], atom.start);
  const forms = elements(ctx.place.siblings).filter((f) => f.end <= ctx.from);
  const previous = forms[forms.length - 1];
  if (!previous) refuse("no form before the cursor");
  return leave([put(previous.start, previous.end, "")], previous.start);
}

/** Return the list or string FORMS or inside them has its mark at POS. */
function markAt(forms: Form[], pos: number): Form | undefined {
  for (const f of forms) {
    if (f.kind !== "list" && f.kind !== "string") continue;
    if (f.open === pos || (f.closed && f.end - 1 === pos)) return f;
    const found = f.kind === "list" ? markAt(f.children, pos) : undefined;
    if (found) return found;
  }
  return undefined;
}

/** Return true when the list or string FORM has nothing inside it. */
function hollow(form: Form): boolean {
  return form.closed && form.end - 1 === form.open + 1;
}

function backwardDelete(ctx: Context): Outcome {
  const pos = ctx.from;
  if (ctx.from !== ctx.to || pos === 0) refuse(PLAIN);
  const at = pos - 1;
  const mark = markAt(ctx.roots, at);
  if (!mark) {
    const inside = ctx.place.inside;
    const escaped = ctx.text[at] === '"' && ctx.text[at - 1] === "\\";
    if (inside?.kind === "string" && escaped) {
      return leave([put(at - 1, pos, "")], at - 1);
    }
    const atom = elements(ctx.place.siblings).find(
      (f) => f.kind === "atom" && f.end === pos && f.end - f.start === 3,
    );
    if (atom && ctx.text.startsWith("#\\", atom.start)) {
      return leave([put(atom.start, pos, "")], atom.start);
    }
    refuse(PLAIN);
  }
  if (!mark.closed) refuse(PLAIN);
  if (mark.open !== at) return move(at);
  if (hollow(mark)) return leave([put(mark.start, mark.end, "")], mark.start);
  return move(mark.start);
}

function forwardDelete(ctx: Context): Outcome {
  const pos = ctx.from;
  if (ctx.from !== ctx.to) refuse(PLAIN);
  const mark = markAt(ctx.roots, pos);
  if (!mark || !mark.closed) refuse(PLAIN);
  if (hollow(mark)) return leave([put(mark.start, mark.end, "")], mark.start);
  return move(pos + 1);
}

/** What can be done without clide, by name. */
const OPERATES: ReadonlyMap<string, Operate> = new Map([
  ["forward-sexp", forwardSexp],
  ["backward-sexp", backwardSexp],
  ["forward-up", forwardUp],
  ["backward-up", backwardUp],
  ["forward-down", forwardDown],
  ["backward-down", backwardDown],
  ["expand-selection", expandSelection],
  ["slurp-forward", slurpForward],
  ["slurp-backward", slurpBackward],
  ["barf-forward", barfForward],
  ["barf-backward", barfBackward],
  ["splice", splice],
  ["raise", raise],
  ["wrap-round", wrapIn("(", ")")],
  ["wrap-square", wrapIn("[", "]")],
  ["kill-sexp", killSexp],
  ["backward-kill-sexp", backwardKillSexp],
  ["backward-delete", backwardDelete],
  ["forward-delete", forwardDelete],
]);

/** Return true when OPERATION can be done here, without clide. */
export function isLocal(operation: string): boolean {
  return OPERATES.has(operation);
}

/**
 * Do OPERATION at the selection START to END of TEXT, without clide.
 * An operation it cannot do, or that cannot be done there, comes back
 * as a refusal with the reason.
 */
export function localEdit(
  text: string,
  operation: string,
  start: number,
  end: number,
): Outcome {
  const operate = OPERATES.get(operation);
  if (!operate) {
    return { ok: false, reason: "needs clide, which is not running" };
  }
  const roots = scan(text);
  const from = Math.min(start, end);
  const to = Math.max(start, end);
  try {
    return operate({ text, roots, from, to, place: placeAt(roots, from) });
  } catch (error) {
    if (error instanceof Refusal) return { ok: false, reason: error.message };
    throw error;
  }
}
