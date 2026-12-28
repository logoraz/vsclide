# Changelog

## 0.5.3 (2026-12-28)

- Add a macro stepper: "Expand Macro" expands the list around the
  cursor once, in a read-only "Macro Expansion" tab, and expands again
  anywhere in the expansion; "Collapse Macro Expansion" undoes the step
  around the cursor. Quoted and backquoted lists are not forms.
- Add "Load ASDF System", which offers the systems the workspace's
  `.asd` files define and loads the one picked, after saving changed
  Lisp files. `vsclide.loadSystem.select` set to `root` loads the system
  at the workspace root without asking.
- Add high debug compile commands, for a top-level form and for a file,
  which compile with debug quality 3 so the debugger keeps more.
- Add "Interrupt Evaluation", which stops what is running in the image
  and opens its debugger.
- Toggle line comments with `;;`, and add "Toggle Comment" and "Toggle
  Block Comment" (`#|...|#`) commands that leave the cursor at the start
  of the last line changed and after the closing `|#`.

## 0.5.2 (2026-12-12)

- Fix indentation of lists of strings, characters and quoted forms: the
  lines align under the first item, as in Emacs.
- Refactor clide to nickname `bordeaux-threads-2` as `bt2` in its
  packages, in place of importing its symbols. No behavior changes.
- Move the repository to Codeberg, with a mirror on GitHub; the package
  links to Codeberg.

## 0.5.1 (2026-12-06)

- Fix the version of the clide system and the README, which still read
  0.4.0 in 0.5.0.

## 0.5.0 (2026-12-06)

- Add paredit, structural editing for Lisp: slurp and barf, splice,
  raise, wrap, kill, join, split, transpose and moves by form, with
  Backspace and Delete that keep brackets paired. clide's reader works
  out the edits, and the basics work in the editor alone.
- Read Scheme: Guile and Guix too, with gexps (`#~`, `#$`, `#$@`),
  `[ ]` lists, `#;` datum comments, nested `#| |#` and `#:keywords`.
  Definitions, binders, `define-module`, `define-record-type` and
  `define-method` are colored as the Common Lisp ones are.
- Read Emacs Lisp: `?a` and `?\C-a` characters, `[ ]` vectors, `#s( )`
  records, `defun` and `cl-defstruct` definitions, `condition-case`
  variables and `pcase` patterns.
- Color and edit `.scm`, `.ss`, `.sld`, `.sps` and `.el` files in the
  editor from clide's reader, with paredit; they need no Lisp image.
- Add templates for Common Lisp files, in the "VSCLIDE: Run Command"
  picker as `template-NAME`: a package with keyword or uninterned names,
  a license header read from the project's license (the `:license` of
  its `.asd`, else its LICENSE file), both together, and a `defsystem`.
  `define-template` in the config adds a template or replaces one.
- Show the page breaks of Lisp files, a line that begins with a form
  feed, as a line across the editor and a ␌; the `vsclide.pageBreaks`
  setting turns them off.
- Add Common Lisp, Scheme and Emacs Lisp files to the New File list, on
  the Welcome screen and in the File menu.
- Fix keyword package names, such as `:cl-user`, losing their color.
- Group the source into arms: clide into `base`, `sexp`, `reader`,
  `scheme`, `elisp` and `extension`, and jekyl into `base`, `reader`
  and `extension`, with the tests to match. The dialects share the
  walker, forms and paredit of `sexp`, and the `languageId` of the
  `document/*` requests names the dialect.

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
