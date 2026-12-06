# vsclide: Architecture

A Common Lisp IDE for VS Code (`:VSCLIDE`). The user supplies the Lisp
(SBCL currently); the extension changes none of the user's settings.

## Two parts

- **clide** (`code/clide`, Common Lisp): a JSON-RPC server that speaks
  slynk and reads Lisp text
- **jekyl** (`code/jekyl`, TypeScript): the extension host; it spawns
  clide and a slynk server, and drives the VS Code API

```
VS Code <-> jekyl <-- JSON-RPC --> clide <-- slynk wire --> image
                                      \-- eclector (no image)
```

## Layout

```
code/clide/   clide.asd, ocicl.csv; clide.lisp (main), startup.lisp,
              parent.lisp, ide.lisp (ide methods), events.lisp
  base/       the core: jsonrpc, slynk-wire, server, slynk-client, hub,
              and one file each for debugger, inspector, stickers,
              language, ...
  sexp/       what every dialect shares: node, dialect, forms, tokens,
              paredit, document
  reader/     Common Lisp, a dialect: reader (eclector), lexicon, forms,
              common-lisp
  scheme/     Scheme (Guile and Guix too), a dialect: reader, lexicon,
              forms, scheme
  elisp/      Emacs Lisp, a dialect: reader, lexicon, forms, elisp
  templates/  text for new files, made from the project: license,
              context, template, common-lisp
  extension/  the user's Lisp: user, config, commands, hooks,
              indentation, vscode, template-commands
  tests/      harness/, then base/, sexp/, reader/, scheme/, elisp/,
              templates/ and extension/ to match
code/jekyl/   extension.ts (main), ide.ts (the controller)
  base/       the core: session, process, jsonrpc, debugger, inspector,
              stickers, language, ...
  reader/     the reader arm: forms, tokens, highlight, indent, paredit,
              ...
  extension/  the user's Lisp: config, commands, editor-calls
  interface/  everything that touches the VS Code API
  webview/    page scripts of the REPL and debugger
  tests/      harness/, then base/, reader/ and extension/ to match
data/syntax/  TextMate grammar, language configuration
```

- clide: `base/` knows nothing of the arms; `sexp/`, `reader/`,
  `scheme/`, `elisp/` and `extension/` sit on it, the dialects on `sexp/`, and
  the files at the top wire everything together
- jekyl: the same arms; `base/` knows nothing of them, and `ide.ts`
  and `interface/` sit on all three
- No `src` directory; directories are named by role

## Runtime

- jekyl spawns clide and a slynk server from the user's Lisp
- Both listen on ephemeral loopback ports; running slynk servers
  (Nyxt's, say) can be attached to as well
- One clide serves any number of slynk connections
- Both processes exit on standard input EOF, so they end with the
  extension however it ends
- An installed extension runs `ocicl install` once per `ocicl.csv`
- Slynk loads from the pinned install, with ocicl's download off, so
  it is never installed into the user's folder

## Protocol

- JSON-RPC 2.0 over a loopback socket, LSP-style `Content-Length`
  framing, UTF-8
- First message is `initialize` with a per-session token
  (`CLIDE_TOKEN`); anything else is refused
- Methods are plain functions registered by name

### `ide/*` (needs a slynk connection)

- `connect`, `disconnect`, `connections`, `features`
- `eval`, `compile`, `compileFile`
- `complete`, `arglist`, `documentation`, `indentation`
- `definitions`, `xref`
- `repl/*`: one mREPL channel per REPL
- `debug/*`, `inspect/*`: debugger and inspector
- `stickers/*`: stickers and breakpoints
- Notifications: `output`, `disconnected`, `repl/prompt`, and so on

### `document/*` (needs no image)

- `symbols {text, languageId?, features?}`: distinct symbols, kind and
  count
- `tokens {text, languageId?, features?}`: typed tokens, UTF-16 offsets
- `paredit {text, languageId?, operation, start, end?}`: the edits of a
  structural operation and the selection after them, UTF-16, or
  `{ok: false, reason}`
- `languageId` names the dialect, `commonlisp` when it is left out;
  `scheme` and `emacs-lisp` are the others so far

### `config/*` (needs no image)

- `problems`: `{path, exists, problems: [{message, line}]}`, what
  loading the user's config found
- `reload`: load the config, and the project's, again and return the same
- `project {root}`: name the folder `root`, or none with null, as the
  project; load its `.vsclide.lisp` and return the same; the reports
  carry the project's own as `project`
- `indentation`: `{rules: [{name, spec}]}`, the rules the user's config
  sets with `define-indentation`, in the order of their names, with
  `spec` in the format of `ide/indentation`

### `commands/*` (needs no image)

- `list`: `{commands: [{name, description}]}`, the commands the user's
  config defines, in the order of their names
- `run {name, connectionId?}`: `{message}`, the string the command
  returned, else null; with no connection open it runs with none

### Requests clide makes of the editor

Unlike the rest, these go from clide to jekyl, which answers them; they
serve the functions of the user's config that talk to VS Code. A
request waits for its reply (30 s, and 5 minutes for a question), and a
question that is cancelled, or not answered in time, is NIL.

- `ui/message {text, level}`: info, warning or error; not waited for
- `ui/input {prompt, default}`: a string, else null
- `ui/choice {prompt, items}`: the index of the item, else null
- `ui/confirm {text}`: true only for yes
- `editor/state {field}`: `path`, `selection` or `text` of the active
  editor; null when none is open
- `editor/insert`, `editor/replaceSelection`, `editor/replaceAll`
  `{text}`: change the active editor in one undoable step; fail when
  none is open

### `events/*` (needs no image)

- `saved {path, connectionId?}`: the editor saved the file; fires the
  save hooks, with the connection if it is open

## Arms

Three sources of knowledge about the code, in order of precedence:

- **slynk**: the running image knows what symbols are
- **eclector**: `reader/reader.lisp` reads the text, tolerant of broken
  input; `sexp/tokens.lisp` walks it for scope and roles;
  `sexp/paredit.lisp` works out structural edits
- **static**: the TextMate grammar and TypeScript scanners; works
  before anything runs

Rules:

- Slynk beats eclector beats the static fallback
- clide starts when the extension activates, so reader colors and
  document completion are there from the start
- Knowledge of forms is data: `reader/forms.lisp` maps a form's name to
  its role and shape; the walker knows no names, so supporting a
  library is one `define-forms` line
- A dialect is a class in `sexp/dialect.lisp`; what it spells its own
  way is a method on it, and a request names it by `languageId`

## jekyl

- `ide.ts` is the controller; `interface/` adapts it to VS Code
- Features come from the REPL (mREPL, split panes), completion,
  definitions and references, compiler notes, signature help,
  stickers, debugger and inspector, indentation, highlighting
- Two key sets (VS Code and Emacs) selected by a context key
- esbuild bundles into `out/`; `tsc` only type-checks; tests run with
  `node --test`

## Extensibility

Your own Lisp, run inside the IDE, as in Emacs and SLY. Shipped in 0.4.0.

- **Config:** `~/.config/vsclide/config.lisp` (`XDG_CONFIG_HOME`, or
  `%APPDATA%\vsclide` on Windows; `CLIDE_CONFIG` overrides), loaded by
  clide at startup in the `clide-user` package
- **Project:** a `.vsclide.lisp` in the workspace folder loads after it,
  only in a trusted workspace, as it is code from whatever was opened
- **Safe:** each form runs alone; a failure is a problem in VS Code,
  never a crash; `VSCLIDE: Reload Config` loads both again
- **Data, not evaluation:** each macro expands to a table entry, so the
  reader arm evaluates nothing

| Macro | Does |
| --- | --- |
| `define-forms` | teach the highlighter your macros |
| `define-indentation` | indent calls to an operator your way |
| `define-command` | a `run-command` method; listed in "VSCLIDE: Run Command" |
| `define-hook` | run on connect, disconnect, save or eval |
| `define-template` | text for a new file; listed as `template-NAME` in the picker |

- **Commands:** CLOS; `:before`, `:after` and `:around` methods work
- **Hooks:** events are classes, so a hook on `event` hears them all;
  each hook fails alone
- **Indentation:** user rules beat the image's, which beat jekyl's table;
  no connection needed
- **The editor:** `show-message`, `ask-input`, `ask-choice`,
  `ask-confirm`, `editor-file`, `editor-selection`, `editor-text`,
  `insert-text`, `replace-selection`, `replace-text`; one undo step per
  edit; commands and hooks alike
- **How:** clide sends requests to jekyl (`ui/*`, `editor/*`) and waits
  for the reply; prompts time out to NIL after 5 minutes

Where: `extension/` holds the macros and tables and serves them
(`user`, `config`, `commands`, `hooks`, `indentation`, `vscode`);
`events.lisp` fires the save hook; jekyl has `interface/config.ts`,
`user-commands.ts`, `editor-events.ts` and `editor-calls.ts`.

Planned: porting clide to egcl, before 1.0.

## Packaging

- Linux & Windows only, for now
- `npm run package` builds a VSIX with `vsce`; it carries
  `ocicl.csv`, not the dependencies
