/**
 * Script of the mREPL webview. It draws what the extension sends, one
 * transcript and one tab per REPL, and sends back what the user types.
 * It has no knowledge of Lisp.
 */

interface VsCodeApi {
  postMessage(message: unknown): void;
}

declare function acquireVsCodeApi(): VsCodeApi;

/** Messages from the extension; replId is absent for ones to all REPLs.
 * A REPL is named by a number of the extension's, and belongs to a group,
 * a connection. */
type Incoming =
  | {
      type: "add";
      replId: number;
      title: string;
      group: number;
      groupName: string;
      /** The REPL this one was split from, shown beside it. */
      splitWith?: number;
    }
  | {
      type: "group";
      group: number;
      groupName: string;
      /** True once the connection has ended; the heading offers to redo it. */
      ended?: boolean;
    }
  | { type: "ungroup"; group: number }
  | { type: "active"; group?: number }
  | { type: "multi"; on: boolean }
  | { type: "remove"; replId: number }
  | { type: "select"; replId?: number }
  | { type: "output"; replId: number; text: string; first?: boolean }
  | { type: "prompt"; replId: number; text: string }
  | { type: "values"; replId: number; values: ReplValue[] }
  | { type: "aborted"; replId: number; message: string }
  | { type: "notice"; replId?: number; text: string }
  | { type: "problem"; text?: string }
  | { type: "clear"; replId?: number };

/** A value a REPL returned: what to show, and where slynk keeps it. */
interface ReplValue {
  text: string;
  entry: number;
  value: number;
}

/** Everything the page keeps for one REPL. */
interface Repl {
  title: string;
  group: number;
  /** Holds the transcript and the input line; shown with its split. */
  pane: HTMLElement;
  transcript: HTMLElement;
  tab: HTMLElement;
  input: HTMLTextAreaElement;
  promptLabel: HTMLElement;
  /** REPLs with the same split are shown side by side. */
  split: number | undefined;
  prompt: string;
  entries: string[];
  position: number;
  draft: string;
  /** True until the first input; output until then is the greeting. */
  greeting: boolean;
}

const vscode = acquireVsCodeApi();
const panes = document.getElementById("panes") as HTMLElement;
const tabs = document.getElementById("tabs") as HTMLElement;
const empty = document.getElementById("empty") as HTMLElement;
const emptyText = empty.textContent ?? "";

/** A heading in the tab list and the tabs under it, one per connection. */
interface Group {
  label: HTMLElement;
  name: HTMLElement;
  /** Holds the buttons of a connection that has ended. */
  actions: HTMLElement;
  body: HTMLElement;
}

const repls = new Map<number, Repl>();
const groups = new Map<number, Group>();
/** True while several connections are open, so the groups are named. */
let multi = false;
/** The group of the active connection, marked in the list. */
let activeGroup: number | undefined;

/** Mark the heading of the active connection's group. */
function markGroups(): void {
  for (const [id, group] of groups) {
    group.label.classList.toggle("current", id === activeGroup);
  }
}
let active: number | undefined;

/** Append VALUE, which a click inspects, to the transcript of REPL. */
function appendValue(repl: Repl, replId: number, value: ReplValue): void {
  const block = document.createElement("div");
  block.className = "value inspectable";
  block.title = "Click to inspect";
  block.textContent = value.text;
  block.addEventListener("click", () =>
    vscode.postMessage({
      type: "inspect",
      replId,
      entry: value.entry,
      value: value.value,
    }),
  );
  repl.transcript.appendChild(block);
  repl.transcript.scrollTop = repl.transcript.scrollHeight;
}

/** Append a block of CLASS to the transcript of REPL and scroll to it. */
function append(repl: Repl, className: string, text: string): void {
  if (text === "") return;
  const last = repl.transcript.lastElementChild;
  const joins = className === "output" || className === "banner";
  if (joins && last?.classList.contains(className)) {
    last.textContent += text;
  } else {
    const block = document.createElement("div");
    block.className = className;
    block.textContent = text;
    repl.transcript.appendChild(block);
  }
  repl.transcript.scrollTop = repl.transcript.scrollHeight;
}

/** The number the next split of the page gets. */
let nextSplit = 1;

/**
 * Make REPL ID the active one: show its pane, and beside it the panes
 * it was split with, and put the cursor in its input.
 */
function select(id: number | undefined): void {
  active = id !== undefined && repls.has(id) ? id : undefined;
  const repl = active === undefined ? undefined : repls.get(active);
  for (const [replId, other] of repls) {
    const shown =
      repl !== undefined &&
      (replId === active ||
        (repl.split !== undefined && other.split === repl.split));
    other.pane.classList.toggle("shown", shown);
    other.tab.classList.toggle("active", replId === active);
    other.tab.classList.toggle("together", shown && replId !== active);
  }
  empty.style.display = repl === undefined ? "block" : "none";
  tabs.classList.toggle("shown", repls.size > 1 || multi);
  if (repl) repl.input.focus();
}

/**
 * Give the heading of GROUP, number ID, its buttons: for a live
 * connection, one to disconnect it, shown while the pointer is over the
 * heading; for one that has ended, to connect it again or to drop its
 * dead tabs.
 */
function showActions(group: Group, id: number, ended: boolean): void {
  group.actions.textContent = "";
  group.label.classList.toggle("ended", ended);
  group.actions.classList.toggle("live", !ended);
  if (!ended) {
    const button = document.createElement("span");
    button.className = "action";
    button.title = "Disconnect";
    button.appendChild(powerIcon());
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      vscode.postMessage({ type: "disconnect", group: id });
    });
    group.actions.appendChild(button);
    return;
  }
  const buttons: [string, string, "reconnect" | "dismiss"][] = [
    ["↻", "Reconnect and open a new mREPL", "reconnect"],
    ["×", "Remove this connection's tabs", "dismiss"],
  ];
  for (const [text, title, type] of buttons) {
    const button = document.createElement("span");
    button.className = "action";
    button.textContent = text;
    button.title = title;
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      vscode.postMessage({ type, group: id });
    });
    group.actions.appendChild(button);
  }
}

/** Return a power symbol, drawn as strokes so no font is needed. */
function powerIcon(): SVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("width", "12");
  svg.setAttribute("height", "12");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.6");
  svg.setAttribute("stroke-linecap", "round");
  const path = document.createElementNS(ns, "path");
  path.setAttribute("d", "M8 1.5v6M4.2 3.9a5.5 5.5 0 1 0 7.6 0");
  svg.appendChild(path);
  return svg;
}

/** Return the chevron of the Explorer's section headers, as an icon. */
function chevronIcon(): SVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("class", "chevron");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("width", "16");
  svg.setAttribute("height", "16");
  svg.setAttribute("fill", "currentColor");
  const path = document.createElementNS(ns, "path");
  path.setAttribute(
    "d",
    "M10.072 8.024L5.715 3.667l.618-.62L11 7.716v.618L6.333 13l-.618-.619 " +
      "4.357-4.357z",
  );
  svg.appendChild(path);
  return svg;
}

/**
 * Return the group GROUP of the tab list, made when new, named NAME. Its
 * heading is a section header, as the Explorer's: a click folds the
 * group, and the open ones share the room.
 */
function groupOf(group: number, name: string): Group {
  const known = groups.get(group);
  if (known) return known;
  const element = document.createElement("div");
  element.className = "group";
  const label = document.createElement("div");
  label.className = "group-name";
  const chevron = chevronIcon();
  const shown = document.createElement("span");
  shown.className = "name";
  shown.textContent = name;
  const actions = document.createElement("span");
  actions.className = "actions";
  label.append(chevron, shown, actions);
  label.addEventListener("click", () => element.classList.toggle("collapsed"));
  const body = document.createElement("div");
  body.className = "group-body";
  element.append(label, body);
  tabs.appendChild(element);
  const made = { label, name: shown, actions, body };
  groups.set(group, made);
  showActions(made, group, false);
  markGroups();
  return made;
}

/** Return a button for a tab: an icon, shown on hover, doing ACTION. */
function tabButton(
  title: string,
  icon: SVGElement,
  action: () => void,
): HTMLElement {
  const button = document.createElement("span");
  button.className = "action";
  button.title = title;
  button.appendChild(icon);
  button.addEventListener("click", (event) => {
    event.stopPropagation();
    action();
  });
  return button;
}

/** Return an icon of strokes PATHS, so no icon font is needed. */
function strokeIcon(...paths: string[]): SVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("width", "14");
  svg.setAttribute("height", "14");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.2");
  svg.setAttribute("stroke-linecap", "round");
  svg.setAttribute("stroke-linejoin", "round");
  for (const d of paths) {
    const path = document.createElementNS(ns, "path");
    path.setAttribute("d", d);
    svg.appendChild(path);
  }
  return svg;
}

/** Add the tab and pane of a new REPL, under its group. */
function add(
  id: number,
  title: string,
  group: number,
  name: string,
  splitWith?: number,
): void {
  if (repls.has(id)) return;
  const pane = document.createElement("div");
  pane.className = "pane";
  const transcript = document.createElement("div");
  transcript.className = "transcript";
  const bar = document.createElement("div");
  bar.className = "bar";
  const promptLabel = document.createElement("span");
  promptLabel.className = "prompt";
  promptLabel.textContent = "CL-USER>";
  const input = document.createElement("textarea");
  input.className = "input-line";
  input.spellcheck = false;
  input.placeholder = "Enter evaluates; Shift+Enter adds a line";
  const interrupt = document.createElement("button");
  interrupt.textContent = "Interrupt";
  interrupt.title = "Interrupt (Ctrl+C)";
  bar.append(promptLabel, input, interrupt);
  pane.append(transcript, bar);
  panes.appendChild(pane);

  const tab = document.createElement("div");
  tab.className = "tab";
  const label = document.createElement("span");
  label.className = "label";
  label.textContent = title;
  const actions = document.createElement("span");
  actions.className = "actions";
  actions.append(
    tabButton(
      "Split",
      strokeIcon("M2.5 2.5h11v11h-11z", "M8 2.5v11"),
      () => vscode.postMessage({ type: "split", replId: id }),
    ),
    tabButton(
      "Close",
      strokeIcon("M2.5 4h11", "M6 4V2.5h4V4", "M4 4l.7 9.5h6.6L12 4"),
      () => vscode.postMessage({ type: "close", replId: id }),
    ),
  );
  tab.append(label, actions);
  groupOf(group, name).body.appendChild(tab);
  tab.addEventListener("click", () => activate(id));

  const origin = splitWith === undefined ? undefined : repls.get(splitWith);
  let split: number | undefined;
  if (origin) {
    origin.split ??= nextSplit++;
    split = origin.split;
  }
  const repl: Repl = {
    title,
    group,
    pane,
    transcript,
    tab,
    input,
    promptLabel,
    split,
    prompt: "CL-USER>",
    entries: [],
    position: 0,
    draft: "",
    greeting: true,
  };
  repls.set(id, repl);

  // Clicking or typing in a pane makes it the active one.
  for (const type of ["focusin", "mousedown"]) {
    pane.addEventListener(type, () => {
      if (active !== id) activate(id);
    });
  }
  input.addEventListener("keydown", (event) => keydown(event, id, repl));
  interrupt.addEventListener("click", () =>
    vscode.postMessage({ type: "interrupt", replId: id }),
  );
  select(id);
}

/** Make REPL ID the active one, and tell the extension. */
function activate(id: number): void {
  select(id);
  vscode.postMessage({ type: "select", replId: id });
}

/** Remove the tab and transcript of REPL ID. */
function remove(id: number): void {
  const repl = repls.get(id);
  if (!repl) return;
  repl.pane.remove();
  repl.tab.remove();
  repls.delete(id);
  const group = groups.get(repl.group);
  if (group && group.body.childElementCount === 0) {
    group.body.parentElement?.remove();
    groups.delete(repl.group);
  }
  if (active === id) active = undefined;
}

/** Send the contents of the input box of REPL ID to it. */
function submit(id: number, repl: Repl): void {
  const text = repl.input.value;
  if (text.trim() === "") return;
  append(repl, "input", `${repl.prompt} ${text}`);
  repl.greeting = false;
  repl.entries.push(text);
  repl.position = repl.entries.length;
  repl.input.value = "";
  repl.draft = "";
  vscode.postMessage({ type: "send", replId: id, text });
}

/** Step through the history: DIRECTION is -1 for older, 1 for newer. */
function recall(repl: Repl, direction: number): void {
  const end = repl.entries.length;
  if (repl.position === end) repl.draft = repl.input.value;
  repl.position = Math.max(0, Math.min(end, repl.position + direction));
  repl.input.value =
    repl.position === end ? repl.draft : repl.entries[repl.position];
}

/** Handle a key in the input box of REPL ID. */
function keydown(event: KeyboardEvent, id: number, repl: Repl): void {
  const { input } = repl;
  if (event.key === "Enter" && !event.shiftKey) {
    event.preventDefault();
    submit(id, repl);
  } else if (event.key === "ArrowUp" && input.selectionStart === 0) {
    event.preventDefault();
    recall(repl, -1);
  } else if (
    event.key === "ArrowDown" &&
    input.selectionEnd === input.value.length
  ) {
    event.preventDefault();
    recall(repl, 1);
  } else if (event.key === "c" && event.ctrlKey) {
    vscode.postMessage({ type: "interrupt", replId: id });
  }
}

/** Return the REPLs a message is for: the one named, else all. */
function targets(replId: number | undefined): Repl[] {
  if (replId === undefined) return [...repls.values()];
  const repl = repls.get(replId);
  return repl ? [repl] : [];
}

window.addEventListener("message", (event: MessageEvent<Incoming>) => {
  const message = event.data;
  switch (message.type) {
    case "add":
      add(
        message.replId,
        message.title,
        message.group,
        message.groupName,
        message.splitWith,
      );
      break;
    case "active":
      activeGroup = message.group;
      markGroups();
      break;
    case "multi":
      multi = message.on;
      tabs.classList.toggle("shown", repls.size > 1 || multi);
      break;
    case "group": {
      // A connection has its heading from the start, REPL or none.
      const group = groupOf(message.group, message.groupName);
      group.name.textContent = message.groupName;
      showActions(group, message.group, message.ended === true);
      break;
    }
    case "ungroup": {
      const group = groups.get(message.group);
      if (group && group.body.childElementCount === 0) {
        group.body.parentElement?.remove();
        groups.delete(message.group);
      }
      break;
    }
    case "remove":
      remove(message.replId);
      break;
    case "select":
      select(message.replId);
      break;
    case "output":
      targets(message.replId).forEach((repl) =>
        append(
          repl,
          message.first || repl.greeting ? "banner" : "output",
          message.text,
        ),
      );
      break;
    case "prompt":
      targets(message.replId).forEach((repl) => {
        repl.prompt = message.text;
        repl.promptLabel.textContent = message.text;
      });
      break;
    case "values":
      targets(message.replId).forEach((repl) =>
        message.values.forEach((value) =>
          appendValue(repl, message.replId, value),
        ),
      );
      break;
    case "aborted":
      targets(message.replId).forEach((repl) =>
        append(repl, "error", message.message || "Evaluation aborted"),
      );
      break;
    case "notice":
      targets(message.replId).forEach((repl) =>
        append(repl, "notice", message.text),
      );
      break;
    case "problem":
      // Shown in place of "No mREPL open", for a start that failed.
      empty.textContent = message.text ?? emptyText;
      break;
    case "clear":
      targets(message.replId).forEach((repl) => {
        repl.transcript.textContent = "";
      });
      break;
  }
});

select(undefined);
vscode.postMessage({ type: "ready" });
