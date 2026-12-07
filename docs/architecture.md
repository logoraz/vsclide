# vsclide: Architecture

A Common Lisp IDE for VS Code (`:VSCLIDE`). You bring the Lisp (SBCL
for now); the extension changes none of your settings.

## Two parts

| Part                 | Language    | Does                           |
| -------------------- | ----------- | ------------------------------ |
| clide (`code/clide`) | Common Lisp | JSON-RPC server; slynk, reader |
| jekyl (`code/jekyl`) | TypeScript  | extension host; drives VS Code |

```
VS Code <-> jekyl <-- JSON-RPC --> clide <-- slynk wire --> image
                                      \-- eclector (no image)
```

## Layout

clide, `code/clide`: `clide.asd`, `clide.lisp` (main), `startup`,
`parent`, `ide` and `events` at the top.

| Directory    | Holds                                                      |
| ------------ | ---------------------------------------------------------- |
| `base/`      | the core: jsonrpc, slynk wire, server, hub, debugger, ...  |
| `sexp/`      | what dialects share: node, dialect, forms, tokens, paredit |
| `reader/`    | Common Lisp, a dialect (eclector)                          |
| `scheme/`    | Scheme, Guile and Guix, a dialect                          |
| `elisp/`     | Emacs Lisp, a dialect                                      |
| `templates/` | text for files, made from the project                      |
| `extension/` | the user's Lisp: config, commands, hooks, ...              |
| `tests/`     | `harness/`, then one directory per arm above               |

jekyl, `code/jekyl`: `extension.ts` (main) and `ide.ts` (controller).

| Directory    | Holds                                                  |
| ------------ | ------------------------------------------------------ |
| `base/`      | the core: session, process, jsonrpc, debugger, ...     |
| `reader/`    | forms, tokens, highlight, indent, paredit, page breaks |
| `extension/` | the user's Lisp: config, commands, editor calls        |
| `interface/` | everything that touches the VS Code API                |
| `webview/`   | page scripts of the REPL and debugger                  |
| `tests/`     | `harness/`, then one directory per arm above           |

`data/syntax/` holds the TextMate grammars and language configurations.

- `base/` knows nothing of the arms; the dialects sit on `sexp/`
- No `src` directory; directories are named by role

## Runtime

- jekyl spawns clide and a slynk server from your Lisp
- Both listen on ephemeral loopback ports; running slynk servers
  (Nyxt's, say) can be attached to as well
- One clide serves any number of slynk connections
- Both processes exit on standard input EOF
- An installed extension runs `ocicl install` once per `ocicl.csv`;
  slynk loads from that install, never into your folder

## Protocol

JSON-RPC 2.0 over a loopback socket, LSP-style `Content-Length`
framing, UTF-8. The first message is `initialize` with a per-session
token (`CLIDE_TOKEN`); anything else is refused. Methods are plain
functions registered by name.

| Group        | Image | Methods                                |
| ------------ | ----- | -------------------------------------- |
| `ide/*`      | yes   | connect, eval, compile, complete, ...  |
| `document/*` | no    | symbols, tokens, paredit               |
| `config/*`   | no    | problems, reload, project, indentation |
| `commands/*` | no    | list, run                              |
| `events/*`   | no    | saved                                  |

`ide/*` also has `repl/*`, `debug/*`, `inspect/*` and `stickers/*`, and
notifications such as `output` and `disconnected`.

`document/*` takes `{text, languageId?, features?}`:

| Method    | Also takes                   | Returns                          |
| --------- | ---------------------------- | -------------------------------- |
| `symbols` |                              | distinct symbols, kind and count |
| `tokens`  |                              | typed tokens, UTF-16 offsets     |
| `paredit` | `operation`, `start`, `end?` | edits and selection, or a reason |

`languageId` names the dialect: `commonlisp` (the default), `scheme` or
`emacs-lisp`.

`config/*` and `commands/*` serve the user's Lisp:

| Method               | Takes                   | Returns                             |
| -------------------- | ----------------------- | ----------------------------------- |
| `config/problems`    |                         | `{path, exists, problems}`          |
| `config/reload`      |                         | the same, after loading again       |
| `config/project`     | `root` or null          | the same; loads `.vsclide.lisp`     |
| `config/indentation` |                         | `{rules: [{name, spec}]}`           |
| `commands/list`      |                         | `{commands: [{name, description}]}` |
| `commands/run`       | `name`, `connectionId?` | `{message}`, else null              |
| `events/saved`       | `path`, `connectionId?` | fires the save hooks                |

### Requests clide makes of the editor

These go from clide to jekyl, for the functions of the user's Lisp that
talk to VS Code. A request waits 30 s for its reply, and a question 5
minutes; a question cancelled or not answered in time is NIL.

| Request                   | Takes               | Answer                        |
| ------------------------- | ------------------- | ----------------------------- |
| `ui/message`              | `text`, `level`     | none; not waited for          |
| `ui/input`                | `prompt`, `default` | a string, else null           |
| `ui/choice`               | `prompt`, `items`   | the index, else null          |
| `ui/confirm`              | `text`              | true only for yes             |
| `editor/state`            | `field`             | `path`, `selection` or `text` |
| `editor/insert`           | `text`              | one undoable step             |
| `editor/replaceSelection` | `text`              | the same                      |
| `editor/replaceAll`       | `text`              | the same                      |

## Arms

Three sources of knowledge about the code, in order of precedence:

| Source            | Knows                                  | When                 |
| ----------------- | -------------------------------------- | -------------------- |
| slynk             | what symbols are, from the image       | connected            |
| eclector and sexp | scope and roles, from the text         | from activation      |
| static            | TextMate grammars, TypeScript scanners | before anything runs |

- Slynk beats the reader beats the static fallback
- Knowledge of forms is data: `reader/forms.lisp` maps a form's name to
  its role and shape, so supporting a library is one `define-forms` line
- A dialect is a class in `sexp/dialect.lisp`; what it spells its own
  way is a method on it, and a request names it by `languageId`

## jekyl

- `ide.ts` is the controller; `interface/` adapts it to VS Code
- Features: REPL (mREPL, split panes), completion, definitions and
  references, compiler notes, signature help, stickers, debugger,
  inspector, indentation, highlighting, paredit, templates
- Two key sets (VS Code and Emacs), chosen by a context key
- esbuild bundles into `out/`; `tsc` only type-checks; tests run with
  `node --test`

## Extensibility

Your own Lisp, run inside the IDE, as in Emacs and SLY. Shipped in 0.4.0;
templates in 0.5.0.

- **Config:** `~/.config/vsclide/config.lisp` (`XDG_CONFIG_HOME`, or
  `%APPDATA%\vsclide` on Windows; `CLIDE_CONFIG` overrides), loaded at
  startup in the `clide-user` package
- **Project:** a `.vsclide.lisp` in the workspace folder loads after it,
  in a trusted workspace only
- **Safe:** each form runs alone; a failure is a problem in VS Code,
  never a crash; `VSCLIDE: Reload Config` loads both again
- **Data, not evaluation:** each macro expands to a table entry

| Macro                | Does                                       |
| -------------------- | ------------------------------------------ |
| `define-forms`       | teach the highlighter your macros          |
| `define-indentation` | indent calls to an operator your way       |
| `define-command`     | listed in "VSCLIDE: Run Command"           |
| `define-hook`        | run on connect, disconnect, save or eval   |
| `define-template`    | text for a file, listed as `template-NAME` |

- **Commands:** CLOS; `:before`, `:after` and `:around` methods work
- **Hooks:** events are classes, so a hook on `event` hears them all;
  each fails alone
- **Indentation:** your rules beat the image's, which beat jekyl's
  table; no connection needed
- **The editor:** `show-message`, `ask-input`, `ask-choice`,
  `ask-confirm`, `editor-file`, `editor-selection`, `editor-text`,
  `insert-text`, `replace-selection`, `replace-text`
- **Templates:** a function of a context (file, system, package name,
  license, author, year) that returns text; `expand-template` composes

Where: `extension/` and `templates/` hold the macros and serve them;
`events.lisp` fires the save hook; jekyl has `interface/config.ts`,
`user-commands.ts`, `editor-events.ts` and `editor-calls.ts`.

Planned: porting clide to egcl, before 1.0.

## Packaging

- Linux and Windows only, for now
- `npm run package` builds a VSIX with `vsce`; it carries `ocicl.csv`,
  not the dependencies