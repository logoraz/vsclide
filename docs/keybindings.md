# Key bindings

VSCLIDE ships two key sets. Both are always installed; the active one
is chosen by the `vsclide.keymap` setting.

| Value    | Style                                                                             |
| -------- | --------------------------------------------------------------------------------- |
| `auto`   | Default. `emacs` if Awesome Emacs Keymap is installed and enabled, else `vscode`. |
| `vscode` | Calva-like, plus VS Code debug keys.                                              |
| `emacs`  | SLY chords, checked against Awesome Emacs Keymap.                                 |

```json
"vsclide.keymap": "vscode"
```

Set it only to override detection. The extension never writes to user
settings.

Editor bindings are active when a Common Lisp file has focus
(`editorLangId == commonlisp`). Debugger bindings are active while the
VSCLIDE debugger is open (`vsclide.debugging`).

## Evaluate

| Command                  | VS Code                     | Emacs     |
| ------------------------ | --------------------------- | --------- |
| Evaluate top-level form  | `Alt+Enter`                 | `C-M-x`   |
| Evaluate last expression | `Ctrl+Enter` (no selection) | `C-x C-e` |
| Evaluate selection       | `Ctrl+Enter` (selection)    | `C-c C-r` |

In the VS Code set, `Ctrl+Enter` replaces Insert Line Below in Lisp
files (as Calva does in Clojure).

## Compile and load

| Command                            | VS Code                  | Emacs     |
| ---------------------------------- | ------------------------ | --------- |
| Compile top-level form             | `Ctrl+Alt+C C`           | `C-c C-c` |
| Compile and load file              | `Ctrl+Alt+C Enter`       | `C-c C-k` |
| Compile top-level form, high debug | `Ctrl+Alt+C Shift+C`     | `C-c C`   |
| Compile and load file, high debug  | `Ctrl+Alt+C Shift+Enter` | `C-c K`   |
| Load ASDF system                   | `Ctrl+Alt+C L`           | `C-c C-l` |
| Interrupt evaluation               | `Ctrl+Alt+C X`           | `C-c C-b` |

The high debug commands compile with debug quality 3, which keeps more
for the debugger to show, as SLY's `C-u C-c C-c` does. `Interrupt
Evaluation` stops what is running in the image and opens its debugger.

`Load ASDF System` offers the systems the `.asd` files of the workspace
define, and loads the one picked after saving the Lisp files that
changed. With `vsclide.loadSystem.select` set to `root` it loads the
system of the `.asd` file at the workspace root without asking.

## REPL and inspector

| Command            | VS Code        | Emacs     |
| ------------------ | -------------- | --------- |
| Open mREPL         | `Ctrl+Alt+C R` | `C-c C-z` |
| Inspect expression | `Ctrl+Alt+C I` | `C-c I`   |

`Ctrl+Alt+M` toggles the mREPL in both sets and from anywhere, like the
terminal's toggle: it hides the panel when the mREPL is showing and
opens it otherwise.

## Macro stepper

`Expand Macro` expands the innermost list around the cursor once and
shows the file with the expansion in place, in a read-only "Macro
Expansion" document. Expand again anywhere in it to step further.
`Collapse Macro Expansion` puts back what the expansion around the
cursor replaced; the document closes with the last one.

| Command         | VS Code        | Emacs     |
| --------------- | -------------- | --------- |
| Expand macro    | `Ctrl+Alt+C M` | `C-c C-m` |
| Collapse macro  | `Ctrl+Alt+C U` | `C-c C-u` |

Collapse is bound in the expansion document only. A form is expanded
alone, so a macro it sees only from around it, such as `macrolet`'s, is
not known to the Lisp.

## Completion and signature help

| Command            | VS Code                       | Emacs        |
| ------------------ | ----------------------------- | ------------ |
| Trigger completion | `Ctrl+Space` (editor default) | `Ctrl+Alt+I` |
| Signature help     | automatic on `Space` and `(`  | same         |

`Ctrl+Alt+I` is also bound by Awesome Emacs Keymap to the same command,
so there is no conflict.

## Comments

`Toggle Comment` comments or uncomments the lines of the selections in
Common Lisp, Scheme and Emacs Lisp files with `;;`. The cursor ends at
the start of the last line changed.
`Toggle Block Comment` wraps the selection in `#|...|#`, or unwraps it,
and leaves the cursor after the closing `|#`.

| Command              | VS Code       | Emacs |
| -------------------- | ------------- | ----- |
| Toggle comment       | `Ctrl+/`      | `C-;` |
| Toggle block comment | `Shift+Alt+A` | `M-;` |

Awesome Emacs Keymap wins over an extension's bindings for the same key,
and so does your own `keybindings.json`. For `C-;` and `M-;` to run
these, bind them there to `vsclide.toggleComment` and
`vsclide.toggleBlockComment`.

## Paredit

Structural editing in Common Lisp files. clide's reader works out each
edit, so it is exact about strings, comments, `#|...|#`, `#+` and `#-`.
Without clide the editor does the basics itself (moves, slurp, barf,
splice, raise, wrap, kill and delete); join, split, transpose,
kill-line and the two splice-killing commands wait for it. An edit that
would leave the text unbalanced is refused, and the status bar says why.
With a selection or several cursors, Backspace and Delete are the
editor's own.

| Command                  | VS Code                  | Emacs                |
| ------------------------ | ------------------------ | -------------------- |
| Forward sexp             | `Ctrl+Alt+P F`           | `C-M-f`              |
| Backward sexp            | `Ctrl+Alt+P B`           | `C-M-b`              |
| Forward up               | `Ctrl+Alt+P N`           | `C-M-n`              |
| Backward up              | `Ctrl+Alt+P U`           | `C-M-u`              |
| Forward down             | `Ctrl+Alt+P D`           | `C-M-d`              |
| Backward down            | `Ctrl+Alt+P P`           | `C-M-p`              |
| Expand selection         | `Ctrl+Alt+P E`           | `C-M-SPC`            |
| Slurp forward            | `Ctrl+Alt+P Right`       | `C-)` or `C-Right`   |
| Barf forward             | `Ctrl+Alt+P Left`        | `C-}` or `C-Left`    |
| Slurp backward           | `Ctrl+Alt+P Shift+Left`  | `C-(` or `C-M-Left`  |
| Barf backward            | `Ctrl+Alt+P Shift+Right` | `C-{` or `C-M-Right` |
| Splice                   | `Ctrl+Alt+P S`           | `M-s`                |
| Splice, kill backward    | `Ctrl+Alt+P Up`          | `M-Up`               |
| Splice, kill forward     | `Ctrl+Alt+P Down`        | `M-Down`             |
| Raise                    | `Ctrl+Alt+P R`           | `M-r`                |
| Wrap round               | `Ctrl+Alt+P (`           | `M-(`                |
| Wrap square              | `Ctrl+Alt+P [`           | `M-[`                |
| Kill sexp                | `Ctrl+Alt+P K`           | `C-M-k`              |
| Backward kill sexp       | `Ctrl+Alt+P Backspace`   | `C-M-Backspace`      |
| Kill line                | `Ctrl+Alt+P L`           | `C-k`                |
| Join                     | `Ctrl+Alt+P J`           | `M-J`                |
| Split                    | `Ctrl+Alt+P X`           | `M-S`                |
| Transpose                | `Ctrl+Alt+P T`           | `C-M-t`              |
| Delete backward, forward | `Backspace`, `Delete`    | same                 |

In the Emacs set, `C-k` kills to the end of the form in Lisp files, as
paredit does, and `M-Up` and `M-Down` replace Move Line.

Awesome Emacs Keymap binds `Ctrl+Right` and `Ctrl+Left` to word movement
in every editor, and it wins over an extension's bindings for the same
key. To use them for slurp and barf in Lisp files, add this to your
`keybindings.json`, which outranks every extension:

```json
{
  "key": "ctrl+right",
  "command": "vsclide.pareditSlurpForward",
  "when": "editorTextFocus && editorLangId == commonlisp && !editorReadonly"
},
{
  "key": "ctrl+left",
  "command": "vsclide.pareditBarfForward",
  "when": "editorTextFocus && editorLangId == commonlisp && !editorReadonly"
}
```

`C-)` and `C-}`, and `C-M-Left` and `C-M-Right` for the backward pair,
need no override.

## Stickers

| Command                  | VS Code              | Emacs           |
| ------------------------ | -------------------- | --------------- |
| Place or remove sticker  | `Ctrl+Alt+C S`       | `C-c C-s C-s`   |
| Replay recordings        | `Ctrl+Alt+C P`       | `C-c C-s C-r`   |
| Toggle break on stickers | `Ctrl+Alt+C B`       | `C-c C-s C-b`   |
| Fetch recordings         | `Ctrl+Alt+C F`       | `C-c C-s C-f`   |
| Clear stickers in form   | `Ctrl+Alt+C K`       | `C-c C-s C-k`   |
| Clear stickers in file   | `Ctrl+Alt+C Shift+K` | `C-c C-s C-S-k` |

"Toggle break on stickers" is slynk's global switch. Source-line
breakpoints (below) break independently of it.

## Debugger

Active while the debugger is open.

| Command       | VS Code        | Emacs       |
| ------------- | -------------- | ----------- |
| Show debugger | `Ctrl+Alt+C D` | `C-c C-d d` |
| Continue      | `F5`           | `C-c C-d c` |
| Abort         | `Shift+F5`     | `C-c C-d a` |
| Step into     | `F11`          | `C-c C-d s` |
| Step next     | `F10`          | `C-c C-d n` |
| Step out      | `Shift+F11`    | `C-c C-d o` |

The VS Code debug keys apply only when `vsclide.debugging` is set and
VS Code's own debugger is not active (`!inDebugMode`).

## Breakpoints

Source-line breakpoints use VS Code's gutter and built-in key, so they
are the same in both sets: click the gutter, or press `F9` to toggle a
breakpoint on the current line. Breakpoints are built on stickers and
take effect at the next compile of the enclosing form.

## Commands without default keys

Available from the command palette (`VSCLIDE:` prefix); bind them in
your own `keybindings.json` if wanted.

| Command                   | ID                             |
| ------------------------- | ------------------------------ |
| Connect                   | `vsclide.connect`              |
| Connect to Running Slynk  | `vsclide.connectToSlynk`       |
| Switch Connection         | `vsclide.switchConnection`     |
| Disconnect                | `vsclide.disconnect`           |
| Restart Lisp              | `vsclide.restart`              |
| Clear Compiler Notes      | `vsclide.clearNotes`           |
| Show Output               | `vsclide.showOutput`           |
| New mREPL                 | `vsclide.newRepl`              |
| New mREPL on Connection   | `vsclide.newReplOn`            |
| Split mREPL               | `vsclide.splitRepl`            |
| Close mREPL               | `vsclide.closeRepl`            |
| Clear mREPL               | `vsclide.clearRepl`            |
| Show Inspector            | `vsclide.showInspector`        |
| Debugger Quit             | `vsclide.debugQuit`            |
| Toggle Break on Signals   | `vsclide.toggleBreakOnSignals` |
| Forget Sticker Recordings | `vsclide.stickerForget`        |
| Inspect Sticker Recording | `vsclide.stickerInspect`       |
