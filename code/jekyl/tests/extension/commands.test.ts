import { strict as assert } from "node:assert";
import { test } from "node:test";
import { parseCommandList, parseCommandMessage } from "../../extension/commands";

test("parseCommandList reads the commands clide lists", () => {
  assert.deepEqual(
    parseCommandList({
      commands: [
        { name: "locutus-hello", description: "Say hello." },
        { name: "locutus-bare", description: null },
        { description: "no name" },
        { name: "" },
        "not an object",
      ],
    }),
    [
      { name: "locutus-hello", description: "Say hello." },
      { name: "locutus-bare", description: undefined },
    ],
  );
});

test("parseCommandList says when the result is not a list", () => {
  assert.deepEqual(parseCommandList({ commands: [] }), []);
  assert.equal(parseCommandList({}), undefined);
  assert.equal(parseCommandList(undefined), undefined);
  assert.equal(parseCommandList("nonsense"), undefined);
});

test("parseCommandMessage is the string the command returned", () => {
  assert.equal(parseCommandMessage({ message: "hello" }), "hello");
  assert.equal(parseCommandMessage({ message: null }), undefined);
  assert.equal(parseCommandMessage({ message: "" }), undefined);
  assert.equal(parseCommandMessage(undefined), undefined);
});
