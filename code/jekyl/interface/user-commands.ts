import * as vscode from "vscode";
import { Ide } from "../base/ide";

/**
 * The commands the user's config file defines, in one picker: the
 * command vsclide.runCommand lists them, runs the one chosen on the
 * active connection, and shows the string it returns.
 */
export class UserCommands {
  /** IDE asks clide for the commands and runs them. */
  constructor(private readonly ide: Ide) {}

  /** Return the disposables of the command that opens the picker. */
  register(): vscode.Disposable[] {
    return [
      vscode.commands.registerCommand("vsclide.runCommand", () => this.pick()),
    ];
  }

  /** Let the user choose a command, and run it. */
  private async pick(): Promise<void> {
    const commands = await this.ide.userCommands();
    if (!commands) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: clide is not running.",
      );
      return;
    }
    if (commands.length === 0) {
      void vscode.window.showInformationMessage(
        "VSCLIDE: config.lisp defines no commands; see define-command.",
      );
      return;
    }
    const choice = await vscode.window.showQuickPick(
      commands.map((command) => ({
        label: command.name,
        detail: command.description,
      })),
      { placeHolder: "Run a command from config.lisp" },
    );
    if (!choice) return;
    try {
      const message = await this.ide.runUserCommand(choice.label);
      if (message) void vscode.window.showInformationMessage(message);
    } catch (error) {
      const text = error instanceof Error ? error.message : String(error);
      void vscode.window.showErrorMessage(`VSCLIDE: ${text}`);
    }
  }
}
