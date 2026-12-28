import { Range, scanForms } from "./forms";

/**
 * One expansion in a text: the form that was at START to END before it
 * was expanded, ORIGINAL, now replaced by the text that is there.
 * INNER holds the expansions that were inside ORIGINAL, with offsets
 * counted from its start, so that collapsing this one gives them back.
 */
export interface Expansion {
  start: number;
  end: number;
  original: string;
  inner: Expansion[];
}

/** A text and the expansions made in it, in the order they start. */
export interface Stepped {
  text: string;
  expansions: Expansion[];
}

/** Return true when the list at RANGE in TEXT is quoted or backquoted. */
function quoted(text: string, range: Range): boolean {
  const before = text[range.start - 1];
  if (before === "`") return true;
  return before === "'" && text[range.start - 2] !== "#";
}

/**
 * Return the innermost list that contains OFFSET in TEXT, or undefined.
 * A cursor just after the closing parenthesis counts as inside, and one
 * just before the opening parenthesis does too. A list that is quoted or
 * backquoted, or inside one, is data or a template, not a form, and
 * there is none then; the commas of a template mean nothing alone.
 */
export function listAt(text: string, offset: number): Range | undefined {
  const lists = scanForms(text).all.filter((r) => text[r.start] === "(");
  let found: Range | undefined;
  for (const range of lists) {
    if (range.start > offset || offset > range.end) continue;
    if (!found || range.end - range.start < found.end - found.start) {
      found = range;
    }
  }
  if (!found) return undefined;
  const inside = found;
  const hidden = lists.some(
    (r) =>
      r.start <= inside.start && inside.end <= r.end && quoted(text, r),
  );
  return hidden ? undefined : found;
}

/**
 * Return TEXT with the lines after the first indented by COLUMN spaces,
 * as the form they replace is, so the expansion lines up where it sits.
 */
export function indentLines(text: string, column: number): string {
  return text.split("\n").join("\n" + " ".repeat(column));
}

/** Return the column of OFFSET in TEXT, counted from 0. */
export function columnOf(text: string, offset: number): number {
  return offset - (text.lastIndexOf("\n", offset - 1) + 1);
}

/** Return TEXT with its case and the space in it ignored. */
function squash(text: string): string {
  return text.replace(/\s+/g, "").toLowerCase();
}

/**
 * Return true when EXPANSION is the form it came from: the form was no
 * macro form. The Lisp prints the form its own way, so only case and
 * space are ignored.
 */
export function unchanged(form: string, expansion: string): boolean {
  return squash(form) === squash(expansion);
}

/** Return the expansions in order of where they start. */
function ordered(expansions: Expansion[]): Expansion[] {
  return [...expansions].sort((a, b) => a.start - b.start || b.end - a.end);
}

/** Return E moved by DELTA, start and end. */
function moved(e: Expansion, delta: number): Expansion {
  return { ...e, start: e.start + delta, end: e.end + delta };
}

/**
 * Replace the form at RANGE of STEPPED by REPLACEMENT, its expansion,
 * and note it. The expansions inside the form go into the new one, the
 * ones after it move, and the ones around it grow or shrink with it.
 */
export function expand(
  stepped: Stepped,
  range: Range,
  replacement: string,
): Stepped {
  const { text, expansions } = stepped;
  const delta = replacement.length - (range.end - range.start);
  const inner: Expansion[] = [];
  const rest: Expansion[] = [];
  for (const e of expansions) {
    if (e.start >= range.start && e.end <= range.end) {
      inner.push(moved(e, -range.start));
    } else if (e.end <= range.start) {
      rest.push(e);
    } else if (e.start >= range.end) {
      rest.push(moved(e, delta));
    } else {
      rest.push({ ...e, end: e.end + delta });
    }
  }
  const made: Expansion = {
    start: range.start,
    end: range.start + replacement.length,
    original: text.slice(range.start, range.end),
    inner,
  };
  return {
    text: text.slice(0, range.start) + replacement + text.slice(range.end),
    expansions: ordered([...rest, made]),
  };
}

/**
 * Return the expansion of STEPPED that is innermost around OFFSET, the
 * one a collapse there undoes, or undefined.
 */
export function expansionAt(
  stepped: Stepped,
  offset: number,
): Expansion | undefined {
  let found: Expansion | undefined;
  for (const e of stepped.expansions) {
    if (e.start > offset || offset > e.end) continue;
    if (!found || e.end - e.start < found.end - found.start) found = e;
  }
  return found;
}

/**
 * Undo the expansion of STEPPED that is innermost around OFFSET: the
 * form comes back, with the expansions that were inside it, and those
 * made inside the expansion since are gone with it. Return undefined
 * when OFFSET is in no expansion.
 */
export function collapse(
  stepped: Stepped,
  offset: number,
): Stepped | undefined {
  const target = expansionAt(stepped, offset);
  if (!target) return undefined;
  const { text, expansions } = stepped;
  const delta = target.original.length - (target.end - target.start);
  const kept: Expansion[] = [];
  for (const e of expansions) {
    if (e === target) continue;
    if (e.start >= target.start && e.end <= target.end) continue;
    if (e.end <= target.start) {
      kept.push(e);
    } else if (e.start >= target.end) {
      kept.push(moved(e, delta));
    } else {
      kept.push({ ...e, end: e.end + delta });
    }
  }
  for (const e of target.inner) kept.push(moved(e, target.start));
  return {
    text:
      text.slice(0, target.start) + target.original + text.slice(target.end),
    expansions: ordered(kept),
  };
}
