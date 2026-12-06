import * as vscode from "vscode";
import { Ide } from "../ide";
import { Session } from "../base/session";
import { ConfigReport, configSummary } from "../extension/config";

/**
 * What clide found in the user's config file and the project's
 * .vsclide.lisp, in the editor: a squiggle and an entry in the Problems
 * panel for each form that failed, and one warning for each file when
 * clide starts, with a way to open it. The command vsclide.reloadConfig
 * loads the files again. The project's file is loaded only for a
 * workspace the user trusts, as it is code from whatever was opened.
 */
export class ConfigProblems implements vscode.Disposable {
  private readonly collection =
    vscode.languages.createDiagnosticCollection("vsclide-config");
  private readonly subscription: () => void;
  private readonly trust: vscode.Disposable;

  /** IDE asks clide; SESSION says when clide is ready to be asked. */
  constructor(
    private readonly ide: Ide,
    session: Session,
  ) {
    this.subscription = session.onState((state) => {
      if (state === "ready") void this.start();
    });
    this.trust = vscode.workspace.onDidGrantWorkspaceTrust(
      () => void this.start(),
    );
  }

  /** Return the disposables of the command that loads the file again. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerCommand("vsclide.reloadConfig", () =>
        this.check(true, true),
      ),
    ];
  }

  /** Name the project to clide, if the workspace is trusted, and look. */
  private async start(): Promise<void> {
    if (vscode.workspace.isTrusted) {
      await this.ide.setProject(
        vscode.workspace.workspaceFolders?.[0]?.uri.fsPath,
      );
    }
    await this.check(false, false);
  }

  /**
   * Ask clide for the report, RELOADING the files first if told to, and
   * show it. With ANNOUNCE, say what happened even when all is well.
   */
  private async check(reload: boolean, announce: boolean): Promise<void> {
    const report = await this.ide.configReport(reload);
    this.collection.clear();
    if (!report) return;
    const files: [ConfigReport | undefined, string][] = [
      [report, "config.lisp"],
      [report.project, ".vsclide.lisp"],
    ];
    const found = files.filter(([file]) => file?.path);
    await Promise.all(
      found.map(([file, name]) =>
        this.show(file as ConfigReport, name, announce),
      ),
    );
    if (found.length === 0 && announce) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: there is no place to look for config.lisp.",
      );
    }
  }

  /** Show what clide found in the file NAME of REPORT. */
  private async show(
    report: ConfigReport,
    name: string,
    announce: boolean,
  ): Promise<void> {
    if (!report.path) return;
    const uri = vscode.Uri.file(report.path);
    this.collection.set(uri, diagnosticsOf(report));
    const summary = configSummary(report, name);
    if (summary) {
      const first = report.problems[0].line;
      const open = `Open ${name}`;
      const choice = await vscode.window.showWarningMessage(summary, open);
      if (choice === open) await openAt(uri, first);
    } else if (announce && (report.exists || name === "config.lisp")) {
      void vscode.window.showInformationMessage(
        report.exists
          ? `VSCLIDE: ${name} loaded.`
          : `VSCLIDE: no ${name} at ${report.path}.`,
      );
    }
  }

  dispose(): void {
    this.subscription();
    this.trust.dispose();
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
