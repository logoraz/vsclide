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
code/clide/   clide.asd, clide.lisp (main), startup.lisp, ocicl.csv,
              tests/
  base/       server, slynk-client, ide, document, and one file each
              for debugger, inspector, stickers, language, ...
  lib/        jsonrpc, slynk-wire, reader, lexicon, forms, tokens, ...
code/jekyl/   extension.ts (wiring), tests/
  base/       controller and process logic; knows no VS Code API
  lib/        pure helpers
  interface/  everything that touches the VS Code API
  webview/    page scripts of the REPL and debugger
data/syntax/  TextMate grammar, language configuration
```

- `base/` holds the stateful parts, `lib/` the pure ones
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

- `symbols {text, features?}`: distinct symbols, kind and count
- `tokens {text, features?}`: typed tokens, UTF-16 offsets

### `config/*` (needs no image)

- `problems`: `{path, exists, problems: [{message, line}]}`, what
  loading the user's config found
- `reload`: load the config again and return the same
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
- **eclector**: `lib/reader.lisp` reads the text, tolerant of broken
  input; `lib/tokens.lisp` walks it for scope and roles
- **static**: the TextMate grammar and TypeScript scanners; works
  before anything runs

Rules:

- Slynk beats eclector beats the static fallback
- clide starts when the extension activates, so reader colors and
  document completion are there from the start
- Knowledge of forms is data: `lib/forms.lisp` maps a form's name to
  its role and shape; the walker knows no names, so supporting a
  library is one `define-forms` line

## jekyl

- `base/ide.ts` is the controller; `interface/` adapts it to VS Code
- Features come from the REPL (mREPL, split panes), completion,
  definitions and references, compiler notes, signature help,
  stickers, debugger and inspector, indentation, highlighting
- Two key sets (VS Code and Emacs) selected by a context key
- esbuild bundles into `out/`; `tsc` only type-checks; tests run with
  `node --test`

## Extensibility

Phase 1 shipped in 0.3.3, phases 2 and 3 are built, and the rest is
planned for 0.4.0. The aim is what Emacs and SLY give a user: their own
Lisp, run inside the IDE, to change how it behaves.

- User code lives in `~/.config/vsclide/config.lisp` (`XDG_CONFIG_HOME`
  is honored, and `%APPDATA%\vsclide` on Windows; `CLIDE_CONFIG` names
  another file), loaded by clide at startup
- A project may add a `.vsclide.lisp` that loads after it, only in a
  trusted workspace, as it would run code from whatever repository is
  opened
- It loads in its own package, each form under `handler-case`; an error
  is reported to VS Code as a problem and never stops clide
- Each extension macro expands to a table entry, as `define-forms` does,
  so the reader arm evaluates nothing and the walker still knows no names
- Extension points:
  - `define-forms`, the lexicon, which exists as data already
  - `define-indentation`, a rule for how calls to one operator are
    indented, as `(define-indentation with-locutus (4 &body))`; jekyl
    puts these over the rules of the image and over its own table, and
    they need no connection
  - `define-command`, which reads like a `defun` and expands to a
    `command` class and a method on the generic `run-command`, so a user
    can also write `:before`, `:after` and `:around` methods
  - `define-hook`, run on connect, disconnect, save or eval results, from
    the editor commands and the REPL;
    each is an event class, so a hook on `event` hears them all, and one
    that fails never stops the others
  - calls into VS Code: `show-message`, `ask-input`, `ask-choice`,
    `ask-confirm`, `editor-file`, `editor-selection`, `editor-text`,
    `insert-text`, `replace-selection` and `replace-text`, plain
    functions for commands and hooks alike, as there is one editor
- VS Code declares commands in `package.json`, so Lisp commands run from
  one "VSCLIDE: Run Command" picker, not as palette entries of their own

The order of the work within 0.4.0:

1. The scaffold of the config file: the `clide-user` package, a loader
   that runs each form alone and reports failures as problems, and
   `define-forms`; `VSCLIDE: Reload Config` loads it again
   1b. `define-indentation`, over the image's rules (built)
2. `define-command` and the picker (built)
3. `define-hook` (built)
4. Calls into VS Code (built), last, as it needed a stable API in jekyl
   and decisions on what user code may do to the editor: all of it, and
   the same for hooks as for commands

Where it lives in clide:

- `lib/extension.lisp`: the `clide-user` package and where the config
  is; `define-forms` stays in `forms.lisp`
- `lib/indentation.lisp`: `define-indentation` and the table of rules
- `lib/vscode.lisp`: the functions that ask VS Code things, and the
  conditions they signal
- `lib/hooks.lisp`: the event classes, the `hook` class, `define-hook`
  and the table of hooks
- `lib/commands.lisp`: the `command` class, the `run-command` generic,
  `define-command` and the table of commands
- `base/extension.lisp`: loads the config file safely, reports errors
  as problems and serves `config/*`
- `base/vscode.lisp`: connects those functions to the server, whose
  `request-client` sends a request to the editor and waits for the reply
- `base/indentation.lisp`: also serves `config/indentation`, the rules
  of the table
- `base/commands.lisp`: serves `commands/*`, running a command with its
  output on standard error and its errors as a JSON-RPC error
- `base/hooks.lisp`: fires the hooks that want an event, in a thread of
  their own; `ide.lisp` fires connect, disconnect and eval events
- `base/events.lisp`: serves `events/*`, what the editor tells clide
- `startup.lisp`: the start routine `main` calls to load the config
  file; top-level files are the interface module
- jekyl, `interface/config.ts`: shows the problems in the Problems panel
  and as a warning, and runs `VSCLIDE: Reload Config`
- jekyl, `interface/user-commands.ts`: the picker of `VSCLIDE: Run
  Command`, which runs the command on the active connection and shows
  the string it returns
- jekyl, `interface/editor-events.ts`: tells clide that a file was
  saved

Porting clide to run on egcl as well as SBCL is separate and comes before
1.0; it does not hold up these stages.

## Packaging

- Linux & Windows only, for now
- `npm run package` builds a VSIX with `vsce`; it carries
  `ocicl.csv`, not the dependencies
