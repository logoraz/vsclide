import * as vscode from "vscode";
import { Session } from "../base/session";
import {
  parseChoice,
  parseConfirm,
  parseField,
  parseInput,
  parseMessage,
  parseText,
} from "../extension/editor-calls";
import { ErrorCode, RpcError } from "../base/jsonrpc";

/**
 * What the user's commands and hooks can ask of VS Code: clide sends
 * requests, and this answers them. Messages and questions are shown
 * to the user; the editor can be read and changed, always the active
 * one, and each change is one step to undo.
 */
export class EditorCalls {
  /** SESSION is where clide's requests come from. */
  constructor(private readonly session: Session) {}

  /** Answer the requests, and return what to dispose of. */
  register(): vscode.Disposable[] {
    const on = (
      method: string,
      handler: (params: unknown) => unknown,
    ): vscode.Disposable =>
      new vscode.Disposable(
        this.session.onRequest(method, (_method, params) => handler(params)),
      );
    return [
      on("ui/message", (params) => this.message(params)),
      on("ui/input", (params) => this.input(params)),
      on("ui/choice", (params) => this.choice(params)),
      on("ui/confirm", (params) => this.confirm(params)),
      on("editor/state", (params) => this.state(params)),
      on("editor/insert", (params) =>
        this.edit(parseText(params), (editor, builder, text) =>
          builder.insert(editor.selection.active, text),
        ),
      ),
      on("editor/replaceSelection", (params) =>
        this.edit(parseText(params), (editor, builder, text) =>
          builder.replace(editor.selection, text),
        ),
      ),
      on("editor/replaceAll", (params) =>
        this.edit(parseText(params), (editor, builder, text) =>
          builder.replace(
            new vscode.Range(
              editor.document.positionAt(0),
              editor.document.positionAt(editor.document.getText().length),
            ),
            text,
          ),
        ),
      ),
    ];
  }

  /** Show a message; the user's reaction is not waited for. */
  private message(params: unknown): null {
    const { text, level } = parseMessage(params);
    const show =
      level === "error"
        ? vscode.window.showErrorMessage
        : level === "warning"
          ? vscode.window.showWarningMessage
          : vscode.window.showInformationMessage;
    void show(text);
    return null;
  }

  /** Ask for a line of text; null when the user cancels. */
  private async input(params: unknown): Promise<string | null> {
    const { prompt, value } = parseInput(params);
    const answer = await vscode.window.showInputBox({ prompt, value });
    return answer ?? null;
  }

  /** Ask to pick an item; its index, or null when the user cancels. */
  private async choice(params: unknown): Promise<number | null> {
    const { prompt, items } = parseChoice(params);
    const picked = await vscode.window.showQuickPick(
      items.map((label, index) => ({ label, index })),
      { placeHolder: prompt },
    );
    return picked?.index ?? null;
  }

  /** Ask to confirm; true only for yes. */
  private async confirm(params: unknown): Promise<boolean> {
    const yes = "Yes";
    const answer = await vscode.window.showWarningMessage(
      parseConfirm(params),
      { modal: true },
      yes,
    );
    return answer === yes;
  }

  /** Return a field of the active editor, null when none is open. */
  private state(params: unknown): string | null {
    const field = parseField(params);
    const editor = vscode.window.activeTextEditor;
    if (!editor) return null;
    switch (field) {
      case "path":
        return editor.document.uri.scheme === "file"
          ? editor.document.uri.fsPath
          : null;
      case "selection":
        return editor.document.getText(editor.selection);
      case "text":
        return editor.document.getText();
    }
  }

  /** Change the active editor with CHANGE, as one step; fail when none. */
  private async edit(
    text: string,
    change: (
      editor: vscode.TextEditor,
      builder: vscode.TextEditorEdit,
      text: string,
    ) => void,
  ): Promise<null> {
    const editor = vscode.window.activeTextEditor;
    if (!editor) throw new RpcError(ErrorCode.NoEditor, "No editor is open.");
    const done = await editor.edit((builder) => change(editor, builder, text));
    if (!done) {
      throw new RpcError(ErrorCode.NoEditor, "The editor refused the edit.");
    }
    return null;
  }
}
