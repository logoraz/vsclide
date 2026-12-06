import { ErrorCode, RpcError } from "../base/jsonrpc";

/** How serious a message to the user is. */
export type MessageLevel = "info" | "warning" | "error";

/** Which part of the active editor clide wants to read. */
export type EditorField = "path" | "selection" | "text";

function invalid(what: string): RpcError {
  return new RpcError(ErrorCode.InvalidParams, what);
}

function fields(params: unknown): Record<string, unknown> {
  if (typeof params !== "object" || params === null) {
    throw invalid("The params must be an object.");
  }
  return params as Record<string, unknown>;
}

function stringField(params: unknown, name: string): string {
  const value = fields(params)[name];
  if (typeof value !== "string") throw invalid(`${name} must be a string.`);
  return value;
}

/** Return the text and level of ui/message; the level defaults to info. */
export function parseMessage(params: unknown): {
  text: string;
  level: MessageLevel;
} {
  const text = stringField(params, "text");
  const level = fields(params).level;
  if (level === undefined || level === null || level === "info") {
    return { text, level: "info" };
  }
  if (level === "warning" || level === "error") return { text, level };
  throw invalid("level must be info, warning or error.");
}

/** Return the prompt, and the starting text if any, of ui/input. */
export function parseInput(params: unknown): {
  prompt: string;
  value: string | undefined;
} {
  const initial = fields(params).default;
  return {
    prompt: stringField(params, "prompt"),
    value: typeof initial === "string" ? initial : undefined,
  };
}

/** Return the prompt and the items of ui/choice. */
export function parseChoice(params: unknown): {
  prompt: string;
  items: string[];
} {
  const items = fields(params).items;
  if (!Array.isArray(items)) throw invalid("items must be an array.");
  return {
    prompt: stringField(params, "prompt"),
    items: items.map((item) => String(item)),
  };
}

/** Return the text of ui/confirm. */
export function parseConfirm(params: unknown): string {
  return stringField(params, "text");
}

/** Return the field of editor/state. */
export function parseField(params: unknown): EditorField {
  const field = fields(params).field;
  if (field === "path" || field === "selection" || field === "text") {
    return field;
  }
  throw invalid("field must be path, selection or text.");
}

/** Return the text of an edit. */
export function parseText(params: unknown): string {
  return stringField(params, "text");
}
