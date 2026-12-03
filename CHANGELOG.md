# Changelog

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
