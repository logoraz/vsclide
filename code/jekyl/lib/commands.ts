/** One command the user's config file defines, as clide lists it. */
export interface UserCommand {
  name: string;
  /** What the command says it does, if its author said. */
  description: string | undefined;
}

/**
 * Return RAW, the result of commands/list, as the commands it holds,
 * or undefined when it is not one. An entry without a name is dropped.
 */
export function parseCommandList(raw: unknown): UserCommand[] | undefined {
  if (typeof raw !== "object" || raw === null) return undefined;
  const { commands } = raw as Record<string, unknown>;
  if (!Array.isArray(commands)) return undefined;
  return commands.flatMap((entry: unknown) => {
    if (typeof entry !== "object" || entry === null) return [];
    const { name, description } = entry as Record<string, unknown>;
    return typeof name === "string" && name !== ""
      ? [
          {
            name,
            description:
              typeof description === "string" ? description : undefined,
          },
        ]
      : [];
  });
}

/**
 * Return the message RAW, the result of commands/run, holds: what the
 * command returned if it was a string, else undefined.
 */
export function parseCommandMessage(raw: unknown): string | undefined {
  if (typeof raw !== "object" || raw === null) return undefined;
  const { message } = raw as Record<string, unknown>;
  return typeof message === "string" && message !== "" ? message : undefined;
}
