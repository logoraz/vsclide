# Changelog

## 0.4.0 (2026-12-05)

- Load a project's `.vsclide.lisp` after the user config, in trusted
  workspaces only; its problems show like the user config's.
- Add `define-command` to the user config: a command reads like a
  `defun`, and the "VSCLIDE: Run Command" picker lists and runs them.
- Add `define-hook`: run code on connect, disconnect, save and eval,
  from the editor and from a REPL; a hook that fails never stops the
  others.
- Add `define-indentation`: set how calls to an operator are indented,
  over the rules of the running Lisp and the standard table, with or
  without a connection.
- Let commands and hooks talk to VS Code: `show-message`, `ask-input`,
  `ask-choice`, `ask-confirm`, `editor-file`, `editor-selection`,
  `editor-text`, `insert-text`, `replace-selection` and `replace-text`.
- Fix disconnecting from a Lisp taking two seconds at times, and the
  reader thread of the connection staying blocked.

## 0.3.3 (2026-12-05)

- Load a user config file, `~/.config/vsclide/config.lisp`, with
  `define-forms`; failures show as problems, and `VSCLIDE: Reload Config`
  loads it again.
- Fix ocicl installing slynk into the folder of the first Lisp file on
  Windows.

## 0.3.2 (2026-12-01)

- Color the forms of classes, conditions and structures: initforms,
  `:report`, slot defaults and BOA constructor lambda lists.
- Color references to types green, in superclass lists, method
  specializers and `:include`: the types the standard defines at once,
  and any other type once a Lisp is connected and knows it. The name
  being defined keeps its own color.
- Color the open files again when code is evaluated, compiled or loaded,
  or a REPL returns, so a new type turns green without an edit.
- Fix method specializers, which were colored as parameters.
- Fix files opened before clide is ready staying half-colored until a
  tab switch.

## 0.3.1 (2026-11-29)

- First release on the VS Code Extension Marketplace and the Open VSX
  Registry.
- Install the Lisp dependencies and start clide when the extension
  activates, so the reader colors and completes from the start.
- Show the state of clide in the status bar.
- Dim suppressed `#+` and `#-` forms from the tokens that color them,
  and gray a reader macro before it has a form.
- Fix indentation of a line after a keyword, as in ASDF systems.
