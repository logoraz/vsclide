import * as vscode from "vscode";
import { landing } from "../reader/comment";

/**
 * Toggling of line comments in Lisp files. The editor does the
 * commenting, with the comment token of the language; this command then
 * puts each cursor where Lisp programmers expect it: at the start of
 * the line, or at the end of the last line of a commented block.
 */
export class Comments {
  /** Register the command, and return what to dispose of. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerTextEditorCommand(
        "vsclide.toggleComment",
        (editor) => this.toggle(editor),
      ),
    ];
  }

  /** Toggle the comments of the lines of EDITOR's selections. */
  private async toggle(editor: vscode.TextEditor): Promise<void> {
    const places = editor.selections.map((selection) =>
      landing({
        startLine: selection.start.line,
        endLine: selection.end.line,
        endCharacter: selection.end.character,
      }),
    );
    await vscode.commands.executeCommand("editor.action.commentLine");
    const document = editor.document;
    editor.selections = places.map((place) => {
      const range = document.lineAt(place.line).range;
      const position = place.end ? range.end : range.start;
      return new vscode.Selection(position, position);
    });
  }
}
