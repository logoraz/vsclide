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
code/clide/   clide.asd, clide.lisp (main), ocicl.csv, tests/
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

## Arms

Three sources of knowledge about the code, in order of precedence:

- **slynk**: the running image knows what symbols are
- **eclector**: `lib/reader.lisp` reads the text, tolerant of broken
  input; `lib/tokens.lisp` walks it for scope and roles
- **static**: the TextMate grammar and TypeScript scanners; works
  before anything runs

Rules:

- Slynk beats eclector beats the static fallback
- clide starts when the extension activates, so reader colours and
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

## Packaging

- Linux & Windows only, for now
- `npm run package` builds a VSIX with `vsce`; it carries
  `ocicl.csv`, not the dependencies
