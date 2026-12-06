import * as vscode from "vscode";
import { pageBreakLines } from "../reader/pagebreaks";

/** The languages whose files hold page breaks. */
const LANGUAGES = new Set(["commonlisp", "scheme", "emacs-lisp"]);

/**
 * Marks a page break of a Lisp file with a line across the editor and
 * a ␌ in the color of Emacs's escape-glyph, where Emacs shows ^L. The
 * symbol is one column wide, as the form feed is, so that selecting,
 * the cursor and deleting all agree with what is seen. The form feed
 * itself is drawn clear, as the editor has no glyph for it, and the
 * manifest turns off the mark it would give a control character. The
 * vsclide.pageBreaks setting turns all of this off.
 */
export class PageBreaks {
  /** The line, across the whole of the line of the break. */
  private readonly rule = vscode.window.createTextEditorDecorationType({
    isWholeLine: true,
    borderStyle: "solid",
    borderWidth: "1px 0 0 0",
    borderColor: new vscode.ThemeColor("editorWhitespace.foreground"),
  });

  /**
   * The ␌, laid over the form feed without a width of its own: both
   * are one column.
   */
  private readonly glyph = vscode.window.createTextEditorDecorationType({
    color: "transparent",
    before: {
      contentText: "\u240c",
      color: new vscode.ThemeColor("terminal.ansiCyan"),
      textDecoration: "none; position: absolute;",
    },
  });

  /** Mark the breaks of the open editors; return what to dispose of. */
  register(): vscode.Disposable[] {
    this.drawAll();
    return [
      this.rule,
      this.glyph,
      vscode.window.onDidChangeVisibleTextEditors(() => this.drawAll()),
      vscode.workspace.onDidChangeTextDocument((change) => {
        for (const editor of vscode.window.visibleTextEditors) {
          if (editor.document === change.document) this.draw(editor);
        }
      }),
      vscode.workspace.onDidChangeConfiguration((change) => {
        if (change.affectsConfiguration("vsclide.pageBreaks")) this.drawAll();
      }),
    ];
  }

  /** Mark the breaks of every visible editor. */
  private drawAll(): void {
    for (const editor of vscode.window.visibleTextEditors) {
      this.draw(editor);
    }
  }

  /** Mark the breaks of EDITOR, or clear them when it holds no Lisp. */
  private draw(editor: vscode.TextEditor): void {
    const { document } = editor;
    const on = vscode.workspace
      .getConfiguration("vsclide")
      .get<boolean>("pageBreaks", true);
    const lines =
      on && LANGUAGES.has(document.languageId)
        ? pageBreakLines(document.getText())
        : [];
    editor.setDecorations(
      this.rule,
      lines.map((n) => new vscode.Range(n, 0, n, 0)),
    );
    editor.setDecorations(
      this.glyph,
      lines.map((n) => new vscode.Range(n, 0, n, 1)),
    );
  }
}
