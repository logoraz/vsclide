import * as vscode from "vscode";
import { Connection, EvalResult, Ide } from "../ide";
import { CompileResult, summarize } from "../base/language";
import {
  Range,
  formBefore,
  packageAt,
  scanForms,
  topLevelFormAt,
} from "../reader/forms";
import { DEFAULT_HOST, parseEndpoint } from "../base/endpoint";
import { DebugPanel } from "./debug-panel";
import { Diagnostics } from "./diagnostics";
import { ReplView } from "./repl";
import { Results } from "./results";
import { Status } from "./status";
import { Stickered, Stickers } from "./stickers";

/** What the commands work with. */
export interface CommandContext {
  ide: Ide;
  results: Results;
  status: Status;
  repl: ReplView;
  panel: DebugPanel;
  diagnostics: Diagnostics;
  stickers: Stickers;
  output: vscode.OutputChannel;
}

/** The debug quality of the high debug compile commands. */
const DEBUG_QUALITY = 3;

/** Return the active editor if it holds Lisp, else tell the user. */
function lispEditor(): vscode.TextEditor | undefined {
  const editor = vscode.window.activeTextEditor;
  if (editor?.document.languageId === "commonlisp") return editor;
  void vscode.window.showInformationMessage(
    "VSCLIDE: open a Common Lisp file first.",
  );
  return undefined;
}

/** Return what OFFSETS span in the document as an editor range. */
function toRange(document: vscode.TextDocument, range: Range): vscode.Range {
  return new vscode.Range(
    document.positionAt(range.start),
    document.positionAt(range.end),
  );
}

/**
 * Evaluate what PICK chooses in the active editor and show the result.
 * PICK gets the text, the cursor offset and the selection (if any),
 * and returns the span to evaluate or undefined for none.
 */
async function evaluateIn(
  context: CommandContext,
  pick: (text: string, offset: number, selection: Range | undefined) =>
    Range | undefined,
): Promise<void> {
  const editor = lispEditor();
  if (!editor) return;
  const document = editor.document;
  const text = document.getText();
  const offset = document.offsetAt(editor.selection.active);
  const selection = editor.selection.isEmpty
    ? undefined
    : {
        start: document.offsetAt(editor.selection.start),
        end: document.offsetAt(editor.selection.end),
      };
  const span = pick(text, offset, selection);
  if (!span) {
    void vscode.window.showInformationMessage("VSCLIDE: no form here.");
    return;
  }
  const code = text.slice(span.start, span.end);
  const packageName = packageAt(text, span.start);
  context.repl.syncPackage(packageName);
  try {
    context.status.connecting();
    // Slynk reads one form per evaluation, so a span holding several,
    // such as a selection, is evaluated form by form. It stops at the
    // first error and shows the last result.
    const forms = scanForms(code).top.map((range) =>
      code.slice(range.start, range.end),
    );
    let result: EvalResult | undefined;
    let last = code;
    for (const form of forms.length > 0 ? forms : [code]) {
      if (result) context.results.log(last, result);
      last = form;
      result = await context.ide.evaluate(form, packageName, true);
      if (!result.ok) break;
    }
    context.status.render();
    if (result) {
      context.results.show(editor, toRange(document, span), last, result);
    }
    void context.stickers.refreshQuietly();
  } catch (error) {
    context.status.render();
    context.output.show(true);
    void vscode.window.showErrorMessage(
      `VSCLIDE: ${(error as Error).message}`,
    );
  }
}

/** Run ACTION; show a failure as an error message and in the log. */
async function guarded(
  context: CommandContext,
  action: () => Promise<void>,
): Promise<void> {
  try {
    await action();
  } catch (error) {
    context.status.render();
    context.output.show(true);
    void vscode.window.showErrorMessage(
      `VSCLIDE: ${(error as Error).message}`,
    );
  }
}

/** Say in a quick pick which connection, and return it; undefined if none. */
async function pickConnection(
  context: CommandContext,
  placeHolder: string,
): Promise<Connection | undefined> {
  const connections = context.ide.connections;
  if (connections.length === 0) return undefined;
  const active = context.ide.active;
  const picked = await vscode.window.showQuickPick(
    connections.map((connection) => ({
      label: connection.name,
      description: `${connection.host}:${connection.port}`,
      detail:
        (connection === active ? "active; " : "") +
        (connection.origin === "spawned"
          ? "started by VSCLIDE, stopped with it"
          : "attached, left running when disconnected"),
      connection,
    })),
    { placeHolder },
  );
  return picked?.connection;
}

/** Pick a connection, and open an mREPL on it. */
async function newReplOn(context: CommandContext): Promise<void> {
  const connection = await pickConnection(
    context,
    "Open an mREPL on which connection?",
  );
  if (connection) await context.repl.create(connection);
}

/** Ask for a running slynk server and attach to it, as sly-connect. */
async function connectToSlynk(context: CommandContext): Promise<void> {
  const text = await vscode.window.showInputBox({
    prompt: "Slynk server to connect to, as host:port or just a port",
    value: `${DEFAULT_HOST}:4005`,
    validateInput: (value) =>
      parseEndpoint(value) ? undefined : "Use host:port, or a port",
  });
  const endpoint = text === undefined ? undefined : parseEndpoint(text);
  if (!endpoint) return;
  const name = await vscode.window.showInputBox({
    prompt: "Name for this connection (Enter for host:port)",
    value: "",
  });
  if (name === undefined) return;
  context.status.connecting();
  const connection = await context.ide.attach(
    endpoint.host,
    endpoint.port,
    name.trim() === "" ? undefined : name.trim(),
  );
  context.status.render();
  const active = context.ide.active === connection;
  const choice = await vscode.window.showInformationMessage(
    `VSCLIDE: connected to ${connection.name}` +
      (active ? "" : "; the editor still uses another connection"),
    ...(active ? [] : ["Make Active"]),
  );
  if (choice === "Make Active") context.ide.setActive(connection.id);
}

/** Choose the connection the editor's requests go to. */
async function switchConnection(context: CommandContext): Promise<void> {
  if (context.ide.connections.length === 0) {
    void vscode.window.showInformationMessage("VSCLIDE: not connected.");
    return;
  }
  const connection = await pickConnection(
    context,
    "Use this connection for evaluation, completion and the rest",
  );
  if (connection) context.ide.setActive(connection.id);
  context.status.render();
}

/**
 * End a connection: the only one, or the one picked. The Lisp VSCLIDE
 * started stops with its connection; an attached server keeps running.
 */
async function disconnect(context: CommandContext): Promise<void> {
  const connections = context.ide.connections;
  const connection =
    connections.length > 1
      ? await pickConnection(context, "Disconnect which connection?")
      : connections[0];
  if (connection) await context.ide.disconnect(connection.id);
}

/** Say what compiling came to: in the log and briefly in the status bar. */
function report(
  context: CommandContext,
  result: CompileResult,
  stickered?: Stickered,
): void {
  const line =
    summarize(result) +
    (stickered
      ? stickered.stuck
        ? ` (${stickered.count} stickers armed)`
        : " (stickers failed to stick)"
      : "");
  context.output.appendLine(`;; ${line}`);
  for (const note of result.notes) {
    const first = note.message.split("\n")[0];
    context.output.appendLine(`;;   ${note.severity}: ${first}`);
  }
  void vscode.window.setStatusBarMessage(`VSCLIDE: ${line}`, 5000);
}

/**
 * Compile and load the selection, or else the top-level form at the
 * cursor, from its place in the file, so that the debugger can show
 * its source, and show what the compiler says of it. With DEBUG, from
 * 0 to 3, it is compiled with that debug quality.
 */
async function compileForm(
  context: CommandContext,
  debug?: number,
): Promise<void> {
  const editor = lispEditor();
  if (!editor) return;
  const document = editor.document;
  const text = document.getText();
  const offset = document.offsetAt(editor.selection.active);
  const span = editor.selection.isEmpty
    ? topLevelFormAt(text, offset, scanForms(text))
    : {
        start: document.offsetAt(editor.selection.start),
        end: document.offsetAt(editor.selection.end),
      };
  if (!span) {
    void vscode.window.showInformationMessage("VSCLIDE: no form here.");
    return;
  }
  const file =
    document.uri.scheme === "file" ? document.uri.fsPath : undefined;
  context.status.connecting();
  const packageName = packageAt(text, span.start);
  context.repl.syncPackage(packageName);
  const stickered = await context.stickers.compile(
    document,
    span,
    file,
    packageName,
    debug,
  );
  const result =
    stickered?.result ??
    (await context.ide.compile(
      text.slice(span.start, span.end),
      span.start,
      file,
      packageName,
      debug,
    ));
  context.status.render();
  context.diagnostics.update(document, span, result);
  report(context, result, stickered);
  void context.stickers.refreshQuietly();
}

/**
 * Save, compile and load the file of the active editor, and show what
 * the compiler says of it. The fasl goes where compile-file puts it,
 * next to the source. With DEBUG, from 0 to 3, it is compiled with
 * that debug quality.
 */
async function compileFile(
  context: CommandContext,
  debug?: number,
): Promise<void> {
  const editor = lispEditor();
  if (!editor) return;
  const document = editor.document;
  if (document.uri.scheme !== "file") {
    void vscode.window.showInformationMessage(
      "VSCLIDE: save the file before compiling it.",
    );
    return;
  }
  await document.save();
  context.status.connecting();
  const result = await context.ide.compileFile(
    document.uri.fsPath,
    true,
    debug,
  );
  context.status.render();
  const notes = result.notes.filter(
    (note) =>
      !note.location?.file || note.location.file === document.uri.fsPath,
  );
  context.diagnostics.update(
    document,
    { start: 0, end: document.getText().length },
    { ...result, notes },
  );
  report(context, result);
  if (result.ok && !result.aborted) {
    const done = await context.stickers.compileStickered(
      document,
      document.uri.fsPath,
      debug,
    );
    if (done.stuck + done.failed > 0) {
      void vscode.window.setStatusBarMessage(
        `VSCLIDE: stickers stuck in ${done.stuck} forms, ` +
          `${done.failed} failed`,
        5000,
      );
    }
    void context.stickers.refreshQuietly();
  }
}

/**
 * Ask for a form and inspect its value. The box offers the selection,
 * or else the form before the cursor, as the default.
 */
async function inspect(context: CommandContext): Promise<void> {
  const editor = vscode.window.activeTextEditor;
  let initial = "";
  let packageName: string | undefined;
  if (editor?.document.languageId === "commonlisp") {
    const document = editor.document;
    const text = document.getText();
    const offset = document.offsetAt(editor.selection.active);
    if (!editor.selection.isEmpty) {
      initial = document.getText(editor.selection);
    } else {
      const form = formBefore(text, offset, scanForms(text));
      if (form) initial = text.slice(form.start, form.end);
    }
    packageName = packageAt(text, offset);
  }
  const code = await vscode.window.showInputBox({
    prompt: "Inspect the value of",
    value: initial,
    valueSelection: [0, initial.length],
  });
  if (code === undefined || code.trim() === "") return;
  await context.panel.inspectExpression(code, packageName);
}

/** Open an untitled editor whose language is LANGUAGE. */
async function newFile(language: string): Promise<void> {
  const document = await vscode.workspace.openTextDocument({ language });
  await vscode.window.showTextDocument(document);
}

/**
 * Register the commands of package.json and return their disposables.
 * Evaluation commands refuse files that are not Common Lisp.
 */
export function registerCommands(
  context: CommandContext,
): vscode.Disposable[] {
  const register = (name: string, action: () => Promise<void>) =>
    vscode.commands.registerCommand(`vsclide.${name}`, action);

  return [
    register("newLispFile", () => newFile("commonlisp")),
    register("newSchemeFile", () => newFile("scheme")),
    register("newElispFile", () => newFile("emacs-lisp")),
    register("connect", () =>
      guarded(context, async () => {
        context.status.connecting();
        const connection = await context.ide.connect();
        context.status.render();
        const { name, version } = connection.info.implementation;
        void vscode.window.showInformationMessage(
          `VSCLIDE: connected to ${connection.name} (${name} ${version})`,
        );
      }),
    ),
    register("connectToSlynk", () =>
      guarded(context, () => connectToSlynk(context)),
    ),
    register("switchConnection", () =>
      guarded(context, () => switchConnection(context)),
    ),
    register("disconnect", () =>
      guarded(context, async () => {
        await disconnect(context);
        context.status.render();
      }),
    ),
    register("restart", () =>
      guarded(context, async () => {
        context.status.connecting();
        const old = context.ide.connections.find((c) => c.origin === "spawned");
        const wasActive = old !== undefined && context.ide.active === old;
        if (old) await context.ide.disconnect(old.id);
        const fresh = await context.ide.start();
        if (wasActive) context.ide.setActive(fresh.id);
        context.status.render();
      }),
    ),
    register("evalTopLevelForm", () =>
      evaluateIn(context, (text, offset, selection) =>
        selection ?? topLevelFormAt(text, offset, scanForms(text))),
    ),
    register("evalLastExpression", () =>
      evaluateIn(context, (text, offset, selection) =>
        selection ?? formBefore(text, offset, scanForms(text))),
    ),
    register("evalSelection", () =>
      evaluateIn(context, (_text, _offset, selection) => selection),
    ),
    register("compileTopLevelForm", () =>
      guarded(context, () => compileForm(context)),
    ),
    register("compileFile", () =>
      guarded(context, () => compileFile(context)),
    ),
    register("compileTopLevelFormDebug", () =>
      guarded(context, () => compileForm(context, DEBUG_QUALITY)),
    ),
    register("compileFileDebug", () =>
      guarded(context, () => compileFile(context, DEBUG_QUALITY)),
    ),
    register("interrupt", () =>
      guarded(context, async () => {
        if (!context.ide.connected) {
          void vscode.window.showInformationMessage(
            "VSCLIDE: not connected.",
          );
          return;
        }
        await context.ide.interrupt();
      }),
    ),
    register("clearNotes", async () => context.diagnostics.clear()),
    register("sticker", async () => {
      const editor = lispEditor();
      if (editor) context.stickers.toggle(editor);
    }),
    register("stickerClearForm", async () => {
      const editor = lispEditor();
      if (editor) context.stickers.clearForm(editor);
    }),
    register("stickerClearFile", async () => {
      const editor = lispEditor();
      if (editor) context.stickers.clearDocument(editor);
    }),
    register("stickerReplay", () =>
      guarded(context, () => context.stickers.replay()),
    ),
    register("stickerFetch", () =>
      guarded(context, () => context.stickers.fetch()),
    ),
    register("stickerForget", () =>
      guarded(context, () => context.stickers.forgetRecordings()),
    ),
    register("stickerToggleBreak", () =>
      guarded(context, () => context.stickers.toggleBreak()),
    ),
    register("stickerInspect", () =>
      guarded(context, async () => {
        const editor = lispEditor();
        if (editor) await context.stickers.inspectAtCursor(editor);
      }),
    ),
    register("openRepl", () => guarded(context, () => context.repl.open())),
    register("toggleRepl", () =>
      guarded(context, () => context.repl.toggle()),
    ),
    register("newRepl", () => guarded(context, () => context.repl.create())),
    register("newReplOn", () => guarded(context, () => newReplOn(context))),
    register("splitRepl", () =>
      guarded(context, () => context.repl.splitActive()),
    ),
    register("closeRepl", () =>
      guarded(context, () => context.repl.closeActive()),
    ),
    register("clearRepl", async () => context.repl.clearActive()),
    register("showDebugger", async () => context.panel.show("debugger")),
    register("showInspector", async () => context.panel.show("inspector")),
    register("inspect", () => guarded(context, () => inspect(context))),
    register("debugContinue", () =>
      guarded(context, () => context.panel.continue())),
    register("debugAbort", () => guarded(context, () => context.panel.abort())),
    register("debugQuit", () => guarded(context, () => context.panel.quit())),
    register("debugStepInto", () =>
      guarded(context, () => context.panel.step("into"))),
    register("debugStepNext", () =>
      guarded(context, () => context.panel.step("next"))),
    register("debugStepOut", () =>
      guarded(context, () => context.panel.step("out"))),
    register("toggleBreakOnSignals", () =>
      guarded(context, () => context.panel.toggleBreakOnSignals())),
    register("showOutput", async () => context.output.show(true)),
  ];
}
