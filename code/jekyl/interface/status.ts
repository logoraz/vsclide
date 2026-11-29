import * as vscode from "vscode";
import { Ide, IdeEvent } from "../base/ide";
import { Session } from "../base/session";

/**
 * The status bar item and the vsclide.lispRunning context key, both
 * following the connections of the IDE controller. The item names the
 * active connection, and with several open a click switches it. With
 * none it shows where clide is: starting, ready, failed or stopped.
 */
export class Status implements vscode.Disposable {
  private readonly item = vscode.window.createStatusBarItem(
    vscode.StatusBarAlignment.Left,
    10,
  );
  private readonly subscription: () => void;
  private readonly clideSubscription: () => void;
  private inDebugger = false;
  private busy = false;

  /** IDE is the controller whose connection is shown; SESSION is clide. */
  constructor(
    private readonly ide: Ide,
    private readonly session: Session,
  ) {
    this.item.command = "vsclide.connect";
    this.subscription = ide.onEvent((event) => this.update(event));
    // A connection attempt keeps its own text until it ends.
    this.clideSubscription = session.onState(() => {
      if (!this.busy) this.render();
    });
    this.render();
  }

  /** Show that a connection attempt is under way. */
  connecting(): void {
    this.busy = true;
    this.item.text = "$(sync~spin) Lisp: starting";
    this.item.tooltip = "Starting the Lisp and connecting to it";
    this.item.show();
  }

  /** Show whether the Lisp is in the debugger, and set the context key. */
  setDebugging(debugging: boolean): void {
    this.inDebugger = debugging;
    void vscode.commands.executeCommand(
      "setContext",
      "vsclide.debugging",
      debugging,
    );
    this.render();
  }

  private update(event: IdeEvent): void {
    if (
      event.type === "connected" ||
      event.type === "disconnected" ||
      event.type === "active"
    ) {
      this.render();
    }
  }

  /** Reflect the state of the connections. */
  render(): void {
    this.busy = false;
    const active = this.ide.active;
    const info = active?.info;
    const others = this.ide.connections.length - 1;
    void vscode.commands.executeCommand(
      "setContext",
      "vsclide.lispRunning",
      info !== undefined,
    );
    void vscode.commands.executeCommand(
      "setContext",
      "vsclide.severalConnections",
      others > 0,
    );
    if (active && info && this.inDebugger) {
      this.item.text = "$(debug) Lisp: debugging";
      this.item.command = "vsclide.showDebugger";
      this.item.tooltip = "The Lisp is in the debugger; click to show it";
    } else if (active && info) {
      const { name, version } = info.implementation;
      const label = active.origin === "spawned"
        ? `${name ?? "Lisp"} ${version ?? ""}`.trim()
        : active.name;
      this.item.text =
        `$(check) ${label}` + (others > 0 ? ` +${others}` : "");
      this.item.command =
        others > 0 ? "vsclide.switchConnection" : "vsclide.disconnect";
      this.item.tooltip =
        `Active connection: ${active.name} (${name} ${version}). ` +
        (others > 0 ? "Click to switch" : "Click to disconnect");
    } else {
      this.renderClide();
    }
    this.item.show();
  }

  /** Show clide, for when no Lisp is connected. */
  private renderClide(): void {
    switch (this.session.state) {
      case "starting":
        this.item.text = "$(sync~spin) clide: starting";
        this.item.tooltip = "Installing dependencies and starting clide";
        this.item.command = undefined;
        break;
      case "ready":
        this.item.text = "$(circle-outline) clide: ready";
        this.item.tooltip = "clide is running; click to start a Lisp";
        this.item.command = "vsclide.connect";
        break;
      case "failed":
        this.item.text = "$(error) clide: failed";
        this.item.tooltip =
          `${this.session.failure ?? "clide did not start"}. ` +
          "Click to try again";
        this.item.command = "vsclide.connect";
        break;
      default:
        this.item.text = "$(circle-slash) clide: stopped";
        this.item.tooltip = "Click to start clide and a Lisp";
        this.item.command = "vsclide.connect";
    }
  }

  dispose(): void {
    this.clideSubscription();
    this.subscription();
    this.item.dispose();
  }
}
