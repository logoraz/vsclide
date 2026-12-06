import * as vscode from "vscode";
import { Session } from "../base/session";
import {
  DELETES,
  MOVES,
  OPERATIONS,
  Outcome,
  commandOf,
  localEdit,
  parseOutcome,
} from "../reader/paredit";

/** The editor command that does what a delete operation stands in for. */
const NATIVE: Record<string, string> = {
  "backward-delete": "deleteLeft",
  "forward-delete": "deleteRight",
};

/**
 * Structural editing of Common Lisp: the commands of reader/paredit.ts, one
 * for each operation. clide's reader decides what to do (the
 * document/paredit request); without it, an editor-side scanner does the
 * basics. Backspace and Delete are among them: a bracket is moved over,
 * and an empty pair goes whole, while anything else is deleted as usual.
 * Only the first selection takes part; with several, the keys act as the
 * editor's own.
 */
export class Paredit {
  constructor(private readonly session: Session) {}

  /** Register the commands, and return what to dispose of. */
  register(): vscode.Disposable[] {
    return OPERATIONS.map((operation) =>
      vscode.commands.registerTextEditorCommand(
        commandOf(operation),
        (editor) => this.run(editor, operation),
      ),
    );
  }

  /** Do OPERATION in EDITOR, or say why it cannot be done. */
  private async run(
    editor: vscode.TextEditor,
    operation: string,
  ): Promise<void> {
    if (DELETES.has(operation) && editor.selections.length !== 1) {
      await this.plain(operation);
      return;
    }
    const document = editor.document;
    const text = document.getText();
    const selection = editor.selection;
    const outcome = await this.outcome(
      text,
      operation,
      document.offsetAt(selection.start),
      document.offsetAt(selection.end),
      document.languageId,
    );
    if (!outcome.ok) {
      if (DELETES.has(operation)) {
        await this.plain(operation);
      } else {
        vscode.window.setStatusBarMessage(`Paredit: ${outcome.reason}`, 3000);
      }
      return;
    }
    if (outcome.edits.length > 0) {
      const done = await editor.edit(
        (builder) => {
          for (const edit of outcome.edits) {
            builder.replace(
              new vscode.Range(
                document.positionAt(edit.start),
                document.positionAt(edit.end),
              ),
              edit.text,
            );
          }
        },
        { undoStopBefore: true, undoStopAfter: true },
      );
      if (!done) return;
    }
    const start = editor.document.positionAt(outcome.start);
    const end = editor.document.positionAt(outcome.end);
    editor.selection = selection.isReversed
      ? new vscode.Selection(end, start)
      : new vscode.Selection(start, end);
    editor.revealRange(new vscode.Range(end, end));
  }

  /**
   * Return what OPERATION comes to at START to END of TEXT: clide's
   * answer when it is running, and for the moves that it refuses, or
   * when it is not running or fails, the editor's own, which reads
   * Common Lisp alone. LANGUAGEID names the dialect of the text.
   */
  private async outcome(
    text: string,
    operation: string,
    start: number,
    end: number,
    languageId: string,
  ): Promise<Outcome> {
    if (this.session.state === "ready") {
      try {
        const reply = parseOutcome(
          await this.session.request("document/paredit", {
            text,
            operation,
            start,
            end,
            languageId,
          }),
        );
        if (reply && (reply.ok || !MOVES.has(operation))) return reply;
      } catch {
        // clide cannot answer; do what can be done here.
      }
    }
    // The editor-side scanner reads Common Lisp alone.
    if (languageId !== "commonlisp") {
      return { ok: false, reason: "clide is not ready" };
    }
    return localEdit(text, operation, start, end);
  }

  /** Do what the key would do without structural editing. */
  private async plain(operation: string): Promise<void> {
    await vscode.commands.executeCommand(NATIVE[operation]);
  }
}
