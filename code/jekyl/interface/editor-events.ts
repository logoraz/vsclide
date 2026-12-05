import * as vscode from "vscode";
import { Ide } from "../base/ide";

/**
 * What happens in the editor that the hooks of the user's config can
 * hear of: for now, a file saved. Each is told to clide, which fires
 * the hooks.
 */
export class EditorEvents {
  /** IDE tells clide what happened. */
  constructor(private readonly ide: Ide) {}

  /** Return the disposables of the listeners. */
  register(): vscode.Disposable[] {
    return [
      vscode.workspace.onDidSaveTextDocument((document) => {
        if (document.uri.scheme === "file") {
          void this.ide.saved(document.uri.fsPath);
        }
      }),
    ];
  }
}
