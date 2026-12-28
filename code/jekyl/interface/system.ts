import * as vscode from "vscode";
import { Ide } from "../ide";
import { systemsIn } from "../reader/asd";
import { Status } from "./status";

/** Where not to look for system definition files: vendored and built. */
const EXCLUDE = "**/{node_modules,ocicl,out,.git}/**";

/** The most definition files looked at. */
const LIMIT = 200;

/** A system the workspace defines, and the file that defines it. */
interface Known {
  name: string;
  file: vscode.Uri;
  /** The folder of the workspace the file is in, if it is at its root. */
  root: boolean;
}

/** What the quick pick offers. */
interface Choice extends vscode.QuickPickItem {
  known: Known;
}

/**
 * Loading an ASDF system of the workspace into the Lisp. The systems
 * come from the defsystem forms of the .asd files in the workspace,
 * which is how it names them without a Lisp, and a quick pick offers
 * them. With vsclide.loadSystem.select set to root, the system of the
 * .asd file at the root of the workspace is loaded without asking; the
 * pick still comes when that leaves a choice, or when there is none.
 * The unsaved Lisp files are saved first, as ASDF reads them from disk.
 */
export class LoadSystem {
  constructor(
    private readonly ide: Ide,
    private readonly status: Status,
  ) {}

  /** Register the command, and return what to dispose of. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerCommand("vsclide.loadSystem", () => this.run()),
    ];
  }

  /** Pick a system, as the settings say, and load it. */
  private async run(): Promise<void> {
    try {
      const known = await this.find();
      if (known.length === 0) {
        void vscode.window.showInformationMessage(
          "VSCLIDE: no .asd file with a system in the workspace.",
        );
        return;
      }
      const chosen = await this.choose(known);
      if (chosen) await this.load(chosen);
    } catch (error) {
      this.status.render();
      void vscode.window.showErrorMessage(
        `VSCLIDE: ${(error as Error).message}`,
      );
    }
  }

  /** Return the systems the .asd files of the workspace define. */
  private async find(): Promise<Known[]> {
    const roots = (vscode.workspace.workspaceFolders ?? []).map(
      (folder) => folder.uri.fsPath,
    );
    const files = await vscode.workspace.findFiles(
      "**/*.asd",
      EXCLUDE,
      LIMIT,
    );
    const known: Known[] = [];
    for (const file of files) {
      const bytes = await vscode.workspace.fs.readFile(file);
      const text = new TextDecoder().decode(bytes);
      const names = systemsIn(text);
      const fallback = (file.path.split("/").pop() ?? "").replace(/\.asd$/, "");
      const root = roots.includes(file.fsPath.replace(/[\\/][^\\/]*$/, ""));
      for (const name of names.length > 0 ? names : [fallback]) {
        known.push({ name, file, root });
      }
    }
    return known.sort(
      (a, b) =>
        Number(b.root) - Number(a.root) ||
        a.file.path.split("/").length - b.file.path.split("/").length ||
        a.file.path.localeCompare(b.file.path) ||
        a.name.localeCompare(b.name),
    );
  }

  /**
   * Return the system to load: the one of the root, when the setting
   * says root and it is the only one, else what the user picks.
   */
  private async choose(known: Known[]): Promise<Known | undefined> {
    const setting = vscode.workspace
      .getConfiguration("vsclide.loadSystem")
      .get<string>("select", "ask");
    if (setting === "root") {
      const atRoot = known.filter((k) => k.root);
      const named = this.named(atRoot);
      if (named) return named;
      if (atRoot.length === 0) {
        void vscode.window.showInformationMessage(
          "VSCLIDE: no .asd file at the workspace root; pick a system.",
        );
      }
      if (atRoot.length > 0) known = atRoot;
    }
    const choices: Choice[] = known.map((k) => ({
      label: k.name,
      description: vscode.workspace.asRelativePath(k.file),
      known: k,
    }));
    const picked = await vscode.window.showQuickPick(choices, {
      placeHolder: "ASDF system to load",
      matchOnDescription: true,
    });
    return picked?.known;
  }

  /**
   * Return the one of the root systems AT to load without asking: the
   * only one, or the one named for its file or its folder.
   */
  private named(atRoot: Known[]): Known | undefined {
    if (atRoot.length === 1) return atRoot[0];
    const folder = (vscode.workspace.workspaceFolders ?? [])[0]?.name;
    const stem = (k: Known) =>
      (k.file.path.split("/").pop() ?? "").replace(/\.asd$/, "");
    const same = atRoot.filter((k) => k.name === stem(k));
    if (same.length === 1) return same[0];
    const byFolder = atRoot.filter((k) => k.name === folder);
    return byFolder.length === 1 ? byFolder[0] : undefined;
  }

  /** Save the Lisp files that changed, then load SYSTEM in the Lisp. */
  private async load(system: Known): Promise<void> {
    for (const document of vscode.workspace.textDocuments) {
      if (
        document.isDirty &&
        document.uri.scheme === "file" &&
        /\.(lisp|asd|cl)$/.test(document.uri.path)
      ) {
        await document.save();
      }
    }
    this.status.connecting();
    const result = await vscode.window.withProgress(
      {
        location: vscode.ProgressLocation.Notification,
        title: `VSCLIDE: loading system ${system.name}`,
      },
      () => this.ide.loadSystem(system.name, system.file.fsPath),
    );
    this.status.render();
    if (result.ok) {
      void vscode.window.showInformationMessage(
        `VSCLIDE: loaded system ${system.name}.`,
      );
    } else if (result.aborted) {
      void vscode.window.showWarningMessage(
        `VSCLIDE: loading system ${system.name} was aborted.`,
      );
    } else {
      void vscode.window.showErrorMessage(
        `VSCLIDE: could not load system ${system.name}.`,
      );
    }
  }
}
