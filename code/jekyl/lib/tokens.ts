/*
 * Color tokens from clide's reader, and how they reach the editor.
 *
 * clide's document/tokens says what each part of a text is, by a type
 * name. Each type is a semantic token type of this extension, and
 * package.json maps it to the scope of the TextMate grammar that colors
 * the same thing, so the colors a user has set for the grammar follow.
 * Types the grammar does not have, as parameters and calls, get scopes
 * the theme can color on its own.
 */

import type { Span } from "./highlight";

/** The semantic token type of each kind of token, and its grammar scope. */
export const TOKEN_SCOPES: Record<string, string> = {
  comment: "comment.line.semicolon.commonlisp",
  blockComment: "comment.block.commonlisp",
  string: "string.quoted.double.commonlisp",
  escape: "constant.character.escape.commonlisp",
  character: "constant.character.commonlisp",
  number: "constant.numeric.commonlisp",
  quote: "keyword.operator.quote.commonlisp",
  functionQuote: "keyword.operator.function.commonlisp",
  readerMacro: "keyword.operator.commonlisp",
  featureTest: "keyword.control.conditional.commonlisp",
  featureOperator: "keyword.control.conditional.commonlisp",
  featureName: "constant.other.feature.commonlisp",
  suppressed: "comment.block.commonlisp",
  special: "keyword.control.commonlisp",
  macro: "keyword.control.commonlisp",
  definer: "storage.type.function.commonlisp",
  definerVariable: "storage.type.commonlisp",
  definerType: "storage.type.class.commonlisp",
  functionName: "entity.name.function.commonlisp",
  variableName: "entity.name.variable.commonlisp",
  typeName: "entity.name.type.commonlisp",
  packageName: "entity.name.namespace.defined.commonlisp",
  packageNameKeyword: "entity.name.namespace.defined.keyword.commonlisp",
  lambdaKeyword: "storage.modifier.lambda-list.commonlisp",
  keywordSymbol: "constant.other.keyword.commonlisp",
  namespace: "entity.name.namespace.commonlisp",
  constantLanguage: "constant.language.commonlisp",
  constantOther: "constant.other.commonlisp",
  specialVariable: "variable.other.special.commonlisp",
  uninterned: "constant.other.uninterned.commonlisp",
  barSymbol: "variable.other.commonlisp",
  parameter: "variable.parameter.commonlisp",
  localVariable: "variable.other.local.commonlisp",
  localFunction: "entity.name.function.local.commonlisp",
  functionCall: "entity.name.function.call.commonlisp",
  typeReference: "support.class.commonlisp"
};

/** The types, in the order of the legend. */
export const TOKEN_TYPES: readonly string[] = Object.keys(TOKEN_SCOPES);

/**
 * What the reader calls a name in a type position that the standard does
 * not define: a type only the running Lisp can say, so it is drawn when
 * the Lisp does, and never named in the legend.
 */
export const TYPE_CANDIDATE = "typeCandidate";

/** One token of the reader: START to END of the text, of TYPE. */
export interface ReaderToken {
  start: number;
  end: number;
  type: string;
}

/** Return the tokens in VALUE, the reply to document/tokens. */
export function parseTokens(value: unknown): ReaderToken[] {
  const tokens = (value as { tokens?: unknown } | null)?.tokens;
  if (!Array.isArray(tokens)) return [];
  const result: ReaderToken[] = [];
  for (const token of tokens) {
    const { start, end, type } = (token ?? {}) as Partial<ReaderToken>;
    if (
      typeof start === "number" &&
      typeof end === "number" &&
      typeof type === "string" &&
      (TOKEN_TYPES.includes(type) || type === TYPE_CANDIDATE) &&
      end > start
    ) {
      result.push({ start, end, type });
    }
  }
  return result;
}

/** What the running Lisp adds to what the reader knows. */
export interface Layers {
  /** Whether the Lisp has NAME, as written in the text, as a macro. */
  isMacro: (name: string) => boolean;
  /** Whether to draw forms that #+ and #- remove as suppressed. */
  suppressed: boolean;
  /**
   * Whether the Lisp knows NAME, written at offset START, as a type;
   * without it no candidate is one.
   */
  isType?: (name: string, start: number) => boolean;
}

/**
 * Return TOKENS of TEXT as spans, with the Lisp's word over the reader's:
 * a call to a macro the Lisp has loaded is a macro, not a function call,
 * and a type candidate the Lisp knows is a type reference.
 */
export function layered(
  text: string,
  tokens: ReaderToken[],
  layers: Layers,
): Span[] {
  const spans: Span[] = [];
  for (const { start, end, type } of tokens) {
    if (type === "suppressed" && !layers.suppressed) continue;
    if (type === TYPE_CANDIDATE) {
      if (layers.isType?.(text.slice(start, end), start)) {
        spans.push({ start, end, kind: "typeReference" });
      }
      continue;
    }
    const macro =
      type === "functionCall" && layers.isMacro(text.slice(start, end));
    spans.push({ start, end, kind: macro ? "macro" : type });
  }
  return spans;
}
