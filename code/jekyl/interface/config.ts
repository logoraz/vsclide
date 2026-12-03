import * as vscode from "vscode";
import { Ide } from "../base/ide";
import { Session } from "../base/session";
import { ConfigReport, configSummary } from "../lib/config";

/**
 * What clide found in the user's config file, in the editor: a squiggle
 * and an entry in the Problems panel for each form that failed, and one
 * warning when clide starts, with a way to open the file. The command
 * vsclide.reloadConfig loads the file again.
 */
export class ConfigProblems implements vscode.Disposable {
  private readonly collection =
    vscode.languages.createDiagnosticCollection("vsclide-config");
  private readonly subscription: () => void;

  /** IDE asks clide; SESSION says when clide is ready to be asked. */
  constructor(
    private readonly ide: Ide,
    session: Session,
  ) {
    this.subscription = session.onState((state) => {
      if (state === "ready") void this.check(false, false);
    });
  }

  /** Return the disposables of the command that loads the file again. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerCommand("vsclide.reloadConfig", () =>
        this.check(true, true),
      ),
    ];
  }

  /**
   * Ask clide for the report, RELOADING the file first if told to, and
   * show it. With ANNOUNCE, say what happened even when all is well.
   */
  private async check(reload: boolean, announce: boolean): Promise<void> {
    const report = await this.ide.configReport(reload);
    this.collection.clear();
    if (!report?.path) {
      if (announce) {
        void vscode.window.showInformationMessage(
          "VSCLIDE: there is no place to look for config.lisp.",
        );
      }
      return;
    }
    const uri = vscode.Uri.file(report.path);
    this.collection.set(uri, diagnosticsOf(report));
    const summary = configSummary(report);
    if (summary) {
      const first = report.problems[0].line;
      const open = "Open config";
      const choice = await vscode.window.showWarningMessage(summary, open);
      if (choice === open) await openAt(uri, first);
    } else if (announce) {
      void vscode.window.showInformationMessage(
        report.exists
          ? "VSCLIDE: config.lisp loaded."
          : `VSCLIDE: no config.lisp at ${report.path}.`,
      );
    }
  }

  dispose(): void {
    this.subscription();
    this.collection.dispose();
  }
}

/** Return one diagnostic for each problem of REPORT, on its line. */
function diagnosticsOf(report: ConfigReport): vscode.Diagnostic[] {
  return report.problems.map((problem) => {
    const line = problem.line - 1;
    const diagnostic = new vscode.Diagnostic(
      new vscode.Range(line, 0, line, Number.MAX_SAFE_INTEGER),
      problem.message,
      vscode.DiagnosticSeverity.Error,
    );
    diagnostic.source = "vsclide";
    return diagnostic;
  });
}

/** Open the file URI with the cursor on LINE, counted from 1. */
async function openAt(uri: vscode.Uri, line: number): Promise<void> {
  const position = new vscode.Position(line - 1, 0);
  await vscode.window.showTextDocument(uri, {
    selection: new vscode.Range(position, position),
  });
}
