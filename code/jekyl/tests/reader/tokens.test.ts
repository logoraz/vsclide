import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { TOKEN_SCOPES, TOKEN_TYPES, layered, parseTokens } from "../../reader/tokens";
import { MANIFEST } from "../harness/textmate";

const manifest = JSON.parse(readFileSync(MANIFEST, "utf8"));

test("parseTokens keeps well-formed tokens of known types", () => {
  const tokens = parseTokens({
    tokens: [
      { start: 0, end: 3, type: "comment" },
      { start: 4, end: 4, type: "comment" },
      { start: 5, end: 8, type: "nonsense" },
      { start: 9, end: 12, type: "typeCandidate" },
      { start: "x", end: 8, type: "string" },
    ],
  });
  assert.deepEqual(tokens, [
    { start: 0, end: 3, type: "comment" },
    { start: 9, end: 12, type: "typeCandidate" },
  ]);
  assert.deepEqual(parseTokens(null), []);
  assert.deepEqual(parseTokens({}), []);
});

test("layered makes a loaded macro of a function call", () => {
  const text = "(my-macro x)";
  const tokens = [{ start: 1, end: 9, type: "functionCall" }];
  const spans = layered(text, tokens, {
    isMacro: (name) => name === "my-macro",
    suppressed: true,
  });
  assert.deepEqual(spans, [{ start: 1, end: 9, kind: "macro" }]);
  const plain = layered(text, tokens, {
    isMacro: () => false,
    suppressed: true,
  });
  assert.equal(plain[0].kind, "functionCall");
});

test("layered draws a type candidate only as the Lisp knows it", () => {
  const text = "(defclass c (a b) ())";
  const tokens = [
    { start: 13, end: 14, type: "typeCandidate" },
    { start: 15, end: 16, type: "typeCandidate" },
  ];
  const layers = { isMacro: () => false, suppressed: true };
  assert.deepEqual(layered(text, tokens, layers), []);
  const spans = layered(text, tokens, {
    ...layers,
    isType: (name) => name === "a",
  });
  assert.deepEqual(spans, [{ start: 13, end: 14, kind: "typeReference" }]);
});

test("layered leaves out suppressed forms when told", () => {
  const tokens = [{ start: 0, end: 4, type: "suppressed" }];
  const layers = { isMacro: () => false };
  assert.equal(layered("#-a b", tokens, { ...layers, suppressed: true }).length, 1);
  assert.equal(layered("#-a b", tokens, { ...layers, suppressed: false }).length, 0);
});

test("every token type has a scope in package.json", () => {
  const scopes = manifest.contributes.semanticTokenScopes[0].scopes;
  for (const type of TOKEN_TYPES) {
    assert.deepEqual(scopes[type], [TOKEN_SCOPES[type]], type);
  }
  assert.deepEqual(Object.keys(scopes).sort(), [...TOKEN_TYPES].sort());
});

test("every custom token type is declared in package.json", () => {
  const declared = new Set<string>(
    manifest.contributes.semanticTokenTypes.map((t: { id: string }) => t.id),
  );
  const standard = new Set([
    "comment",
    "string",
    "number",
    "parameter",
    "namespace",
    "macro",
  ]);
  for (const type of TOKEN_TYPES) {
    assert.ok(standard.has(type) || declared.has(type), type);
  }
});
