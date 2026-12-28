import * as vscode from "vscode";
import { Ide } from "../ide";
import { packageAt } from "../reader/forms";
import {
  Stepped,
  collapse,
  columnOf,
  expand,
  expansionAt,
  indentLines,
  listAt,
  unchanged,
} from "../reader/macrostep";

/** The scheme of the read-only documents that show expansions. */
export const SCHEME = "vsclide-macrostep";

/** How long to wait for the editor to take a new text, in ms. */
const REFRESH_WAIT = 1000;

/** What the view of one source shows. */
interface View {
  stepped: Stepped;
  languageId: string;
}

/**
 * The macro stepper. Expand takes the innermost list around the cursor,
 * has the Lisp expand it once, and shows the file with the expansion in
 * the place of the form in a read-only document, "Macro Expansion",
 * where the expansion can be expanded again, anywhere in it. Collapse
 * puts back what the innermost expansion around the cursor replaced,
 * and the document closes with the last one.
 *
 * The expansion is of the form alone, in the package it is read in. The
 * macros a form sees only from around it, such as macrolet's, are not
 * known to the Lisp, so a form that uses one does not expand as it
 * would there.
 */
export class Macrostep implements vscode.TextDocumentContentProvider {
  private readonly views = new Map<string, View>();
  private readonly changed = new vscode.EventEmitter<vscode.Uri>();
  private readonly marks = vscode.window.createTextEditorDecorationType({
    backgroundColor: new vscode.ThemeColor(
      "editor.inactiveSelectionBackground",
    ),
  });

  readonly onDidChange = this.changed.event;

  constructor(private readonly ide: Ide) {}

  /** Register the commands and documents, and return what to dispose of. */
  register(): vscode.Disposable[] {
    return [
      this.changed,
      this.marks,
      vscode.workspace.registerTextDocumentContentProvider(SCHEME, this),
      vscode.workspace.onDidCloseTextDocument((document) => {
        if (document.uri.scheme === SCHEME) {
          this.views.delete(document.uri.toString());
        }
      }),
      vscode.window.onDidChangeVisibleTextEditors((editors) => {
        for (const editor of editors) this.mark(editor);
      }),
      vscode.commands.registerTextEditorCommand(
        "vsclide.macrostep",
        (editor) => this.step(editor),
      ),
      vscode.commands.registerTextEditorCommand(
        "vsclide.macrostepCollapse",
        (editor) => this.unstep(editor),
      ),
    ];
  }

  /** Return the text of the view URI shows. */
  provideTextDocumentContent(uri: vscode.Uri): string {
    return this.views.get(uri.toString())?.stepped.text ?? "";
  }

  /**
   * Return the URI of the view of the source SOURCE, titled with the
   * name of the source and "(expansion)" before its extension.
   */
  private viewUri(source: vscode.Uri): vscode.Uri {
    const name = source.path.split("/").pop() || "untitled";
    const dot = name.lastIndexOf(".");
    const title =
      dot > 0
        ? `${name.slice(0, dot)} (expansion)${name.slice(dot)}`
        : `${name} (expansion)`;
    return vscode.Uri.from({
      scheme: SCHEME,
      path: `/Macro Expansion/${title}`,
      query: source.toString(),
    });
  }

  /** Expand once the list around the cursor of EDITOR. */
  private async step(editor: vscode.TextEditor): Promise<void> {
    if (!this.ide.connected) {
      void vscode.window.showInformationMessage("VSCLIDE: not connected.");
      return;
    }
    const document = editor.document;
    const inView = document.uri.scheme === SCHEME;
    const uri = inView ? document.uri : this.viewUri(document.uri);
    const stepped: Stepped = inView
      ? (this.views.get(uri.toString())?.stepped ?? {
          text: document.getText(),
          expansions: [],
        })
      : { text: document.getText(), expansions: [] };
    const offset = document.offsetAt(editor.selection.active);
    const range = listAt(stepped.text, offset);
    if (!range) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: no form at the cursor.",
      );
      return;
    }
    const form = stepped.text.slice(range.start, range.end);
    let reply;
    try {
      reply = await this.ide.macroexpand(form, packageAt(stepped.text, offset));
    } catch (error) {
      void vscode.window.showErrorMessage(
        `VSCLIDE: macro expansion failed: ${(error as Error).message}`,
      );
      return;
    }
    if (!reply.ok || reply.expansion === null) {
      void vscode.window.showErrorMessage(
        `VSCLIDE: macro expansion failed: ${reply.error ?? "unknown"}`,
      );
      return;
    }
    if (unchanged(form, reply.expansion)) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: not a macro form.",
      );
      return;
    }
    const column = columnOf(stepped.text, range.start);
    const next = expand(
      stepped,
      range,
      indentLines(reply.expansion, column),
    );
    await this.show(
      uri,
      next,
      document.languageId,
      editor.viewColumn,
      range.start,
    );
  }

  /** Put back what the innermost expansion around the cursor replaced. */
  private async unstep(editor: vscode.TextEditor): Promise<void> {
    const document = editor.document;
    const key = document.uri.toString();
    const view = this.views.get(key);
    if (document.uri.scheme !== SCHEME || !view) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: not in a macro expansion.",
      );
      return;
    }
    const offset = document.offsetAt(editor.selection.active);
    const target = expansionAt(view.stepped, offset);
    const next = collapse(view.stepped, offset);
    if (!target || !next) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: no expansion at the cursor.",
      );
      return;
    }
    if (next.expansions.length === 0) {
      this.views.delete(key);
      await vscode.commands.executeCommand(
        "workbench.action.closeActiveEditor",
      );
      return;
    }
    await this.show(
      document.uri,
      next,
      view.languageId,
      editor.viewColumn,
      target.start,
    );
  }

  /**
   * Show STEPPED in the view URI, with the cursor at OFFSET, in the
   * column COLUMN, once the editor has the new text.
   */
  private async show(
    uri: vscode.Uri,
    stepped: Stepped,
    languageId: string,
    column: vscode.ViewColumn | undefined,
    offset: number,
  ): Promise<void> {
    const key = uri.toString();
    const open = vscode.workspace.textDocuments.some(
      (document) => document.uri.toString() === key,
    );
    this.views.set(key, { stepped, languageId });
    if (open) await this.refresh(uri);
    let document = await vscode.workspace.openTextDocument(uri);
    if (document.languageId !== languageId) {
      document = await vscode.languages.setTextDocumentLanguage(
        document,
        languageId,
      );
    }
    const position = document.positionAt(offset);
    const editor = await vscode.window.showTextDocument(document, {
      viewColumn: column,
      preview: true,
      selection: new vscode.Range(position, position),
    });
    this.mark(editor);
  }

  /** Have the editor take the new text of the view URI, and wait for it. */
  private async refresh(uri: vscode.Uri): Promise<void> {
    const key = uri.toString();
    const done = new Promise<void>((resolve) => {
      const timer = setTimeout(finish, REFRESH_WAIT);
      const listener = vscode.workspace.onDidChangeTextDocument((event) => {
        if (event.document.uri.toString() === key) finish();
      });
      function finish(): void {
        clearTimeout(timer);
        listener.dispose();
        resolve();
      }
    });
    this.changed.fire(uri);
    await done;
  }

  /** Shade the expansions in EDITOR, when it shows a view. */
  private mark(editor: vscode.TextEditor): void {
    const document = editor.document;
    if (document.uri.scheme !== SCHEME) return;
    const view = this.views.get(document.uri.toString());
    editor.setDecorations(
      this.marks,
      (view?.stepped.expansions ?? []).map(
        (e) =>
          new vscode.Range(
            document.positionAt(e.start),
            document.positionAt(e.end),
          ),
      ),
    );
  }
}
