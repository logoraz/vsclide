/** One form of the user's config file that failed. */
export interface ConfigProblem {
  message: string;
  /** The 1-based line the form begins on. */
  line: number;
}

/** What loading the user's config file found, as clide reports it. */
export interface ConfigReport {
  /** The file looked at, or undefined when there is no place to look. */
  path: string | undefined;
  exists: boolean;
  problems: ConfigProblem[];
  /** What loading the project's file found, when there is a project. */
  project?: ConfigReport;
}

/**
 * Return RAW, the result of config/problems or config/reload, as a
 * report, or undefined when it is not one. A problem without a message
 * and a line is dropped.
 */
export function parseConfigReport(raw: unknown): ConfigReport | undefined {
  if (typeof raw !== "object" || raw === null) return undefined;
  const { path, exists, problems, project } = raw as Record<string, unknown>;
  const found = Array.isArray(problems) ? problems : [];
  const projectReport = parseConfigReport(project);
  return {
    ...(projectReport ? { project: projectReport } : {}),
    path: typeof path === "string" ? path : undefined,
    exists: exists === true,
    problems: found.flatMap((entry: unknown) => {
      if (typeof entry !== "object" || entry === null) return [];
      const { message, line } = entry as Record<string, unknown>;
      return typeof message === "string" &&
        typeof line === "number" &&
        Number.isInteger(line) &&
        line >= 1
        ? [{ message, line }]
        : [];
    }),
  };
}

/**
 * Return one sentence about the problems of REPORT, naming the first,
 * or undefined when there are none. NAME is the file the report is of.
 */
export function configSummary(
  report: ConfigReport,
  name = "config.lisp",
): string | undefined {
  const [first] = report.problems;
  if (!first) return undefined;
  const count = report.problems.length;
  const what = count === 1 ? "1 problem" : `${count} problems`;
  const where = `the first, on line ${first.line}: ${first.message}`;
  return `VSCLIDE: ${name} has ${what}; ${where}`;
}
