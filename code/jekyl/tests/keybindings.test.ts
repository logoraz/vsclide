import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { activeKeymap } from "../base/keymap";
import { OPERATIONS, commandOf } from "../reader/paredit";
import { MANIFEST } from "./harness/textmate";

interface Binding {
  command: string;
  key: string;
  when: string;
}

const manifest = JSON.parse(readFileSync(MANIFEST, "utf8"));
const bindings: Binding[] = manifest.contributes.keybindings;
const commands = new Set<string>(
  manifest.contributes.commands.map((c: { command: string }) => c.command),
);

/** Return the bindings of the key map NAME. */
function keymap(name: string): Binding[] {
  return bindings.filter((b) => b.when.includes(`vsclide.activeKeymap == '${name}'`));
}

/** Editing keys that every key map shares, so they name no key map. */
const SHARED = new Set([
  "vsclide.indent",
  "vsclide.newlineAndIndent",
  "vsclide.toggleRepl",
  "vsclide.pareditBackwardDelete",
  "vsclide.pareditForwardDelete",
]);

test("every binding belongs to exactly one key map, or is shared", () => {
  for (const binding of bindings) {
    const maps = ["vscode", "emacs"].filter((name) =>
      binding.when.includes(`vsclide.activeKeymap == '${name}'`),
    );
    const expected = SHARED.has(binding.command) ? 0 : 1;
    assert.equal(maps.length, expected, `${binding.key} ${binding.command}`);
  }
});

test("bindings run contributed commands", () => {
  for (const binding of bindings) {
    assert.ok(
      commands.has(binding.command) ||
        binding.command === "editor.action.triggerSuggest",
      binding.command,
    );
  }
});

test("a key map has no key twice for the same condition", () => {
  for (const name of ["vscode", "emacs"]) {
    const seen = new Set<string>();
    for (const binding of keymap(name)) {
      const id = `${binding.key} | ${binding.when}`;
      assert.ok(!seen.has(id), `${name}: ${id}`);
      seen.add(id);
    }
  }
});

test("no key of a key map hides a chord of the same one", () => {
  for (const name of ["vscode", "emacs"]) {
    const keys = new Set(keymap(name).map((b) => b.key));
    for (const key of keys) {
      for (const other of keys) {
        assert.ok(
          !other.startsWith(key + " "),
          `${name}: ${key} is the start of ${other}`,
        );
      }
    }
  }
});

test("the key maps bind the same commands", () => {
  const commandsOf = (name: string) =>
    new Set(keymap(name).map((b) => b.command));
  const vscode = commandsOf("vscode");
  const emacs = commandsOf("emacs");
  // Ctrl+Space is the editor's own in the VS Code set.
  emacs.delete("editor.action.triggerSuggest");
  assert.deepEqual([...vscode].sort(), [...emacs].sort());
});

test("the keymap setting offers auto, both sets, and defaults to auto", () => {
  const setting = manifest.contributes.configuration.properties[
    "vsclide.keymap"
  ];
  assert.deepEqual(setting.enum, ["auto", "vscode", "emacs"]);
  assert.equal(setting.default, "auto");
});

test("auto picks emacs only when Awesome Emacs Keymap is present", () => {
  assert.equal(activeKeymap("auto", true), "emacs");
  assert.equal(activeKeymap("auto", false), "vscode");
});

test("an explicit keymap setting wins over detection", () => {
  assert.equal(activeKeymap("vscode", true), "vscode");
  assert.equal(activeKeymap("emacs", false), "emacs");
});

test("an unknown keymap setting falls back to auto", () => {
  assert.equal(activeKeymap("bogus", true), "emacs");
  assert.equal(activeKeymap(undefined, false), "vscode");
});

test("every paredit operation has a command and a key in each key map", () => {
  for (const operation of OPERATIONS) {
    const command = commandOf(operation);
    assert.ok(commands.has(command), command);
    const maps = ["vscode", "emacs"].filter((name) =>
      keymap(name).some((b) => b.command === command),
    );
    const shared = bindings.some(
      (b) => b.command === command && SHARED.has(command),
    );
    assert.ok(shared || maps.length === 2, `${command}: ${maps.join(",")}`);
  }
});

test("structural editing keys work in every dialect clide reads", () => {
  const dialects = ["commonlisp", "scheme", "emacs-lisp"];
  for (const binding of bindings) {
    if (!binding.command.startsWith("vsclide.paredit")) continue;
    for (const id of dialects) {
      assert.ok(binding.when.includes(id), `${binding.key} lacks ${id}`);
    }
  }
});

test("each language of the manifest has a configuration and grammar", () => {
  const { languages, grammars } = manifest.contributes;
  for (const language of languages) {
    assert.ok(
      grammars.some((g: { language: string }) => g.language === language.id),
      `no grammar for ${language.id}`,
    );
    const file = MANIFEST.replace("package.json", language.configuration);
    JSON.parse(readFileSync(file, "utf8"));
  }
});
