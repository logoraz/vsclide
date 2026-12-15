import * as vscode from "vscode";
import { blockEnd, lastLine } from "../reader/comment";

/**
 * Toggling of comments in Lisp files. The editor does the commenting,
 * with the comment tokens of the language; these commands then put the
 * cursor where Lisp programmers expect it. A line comment leaves it at
 * the start of the last line it changed; a block comment, #|...|#,
 * leaves it after the closing |#.
 */
export class Comments {
  /** Register the commands, and return what to dispose of. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerTextEditorCommand(
        "vsclide.toggleComment",
        (editor) => this.toggle(editor),
      ),
      vscode.commands.registerTextEditorCommand(
        "vsclide.toggleBlockComment",
        (editor) => this.toggleBlock(editor),
      ),
    ];
  }

  /** Toggle the comments of the lines of EDITOR's selections. */
  private async toggle(editor: vscode.TextEditor): Promise<void> {
    const lines = editor.selections.map((selection) =>
      lastLine({
        startLine: selection.start.line,
        endLine: selection.end.line,
        endCharacter: selection.end.character,
      }),
    );
    await vscode.commands.executeCommand("editor.action.commentLine");
    const document = editor.document;
    editor.selections = lines.map((line) => {
      const position = document.lineAt(line).range.start;
      return new vscode.Selection(position, position);
    });
  }

  /**
   * Toggle the block comment around the selection of EDITOR, and put
   * the cursor at the end of it. With no selection or several, the
   * editor's own command acts alone.
   */
  private async toggleBlock(editor: vscode.TextEditor): Promise<void> {
    const document = editor.document;
    const single = editor.selections.length === 1 && !editor.selection.isEmpty;
    const before = document.getText();
    const end = document.offsetAt(editor.selection.end);
    await vscode.commands.executeCommand("editor.action.blockComment");
    if (!single) return;
    const position = document.positionAt(
      blockEnd(end, before, document.getText()),
    );
    editor.selection = new vscode.Selection(position, position);
  }
}
