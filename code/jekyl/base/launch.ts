import * as path from "node:path";
import { LaunchOptions } from "./process";

/** What the launch of the Lisp processes depends on. */
export interface LaunchContext {
  /** Root of the extension: the checkout while developing. */
  extensionPath: string;
  /** Root of the open workspace folder, if any. */
  workspacePath?: string;
  /** The Lisp implementation executable, for example "sbcl". */
  lispCommand: string;
  /** Receives one line of process output at a time. */
  log: (line: string) => void;
}

/** Make sure ASDF is there even when no init file loads it. */
const REQUIRE_ASDF = "(require :asdf)";

/**
 * Print the announcement: a fresh line, so it is not glued to other
 * output, then the JSON object jekyl looks for.
 */
const ANNOUNCE =
  '(progn (fresh-line) (format t "{\\"port\\":~d}~%" PORT) (finish-output))';

/**
 * Block until standard input ends, then exit. The extension holds it
 * open as a pipe, so it ends when the extension is gone, and a Lisp
 * that outlives VS Code would otherwise run on, orphaned.
 */
const WATCH_PARENT =
  "(loop (unless (read-char *standard-input* nil nil) " +
  "(sb-ext:exit :code 0 :abort t)))";

/**
 * Load slynk with the ocicl runtime's download switched off, then put
 * it back: slynk comes from the pinned install of clide, and a miss
 * must fail, not fetch slynk into the user's folder, which is where
 * this process runs.
 */
const LOAD_SLYNK =
  '(let ((flag (find-symbol "*DOWNLOAD*" "OCICL-RUNTIME"))) ' +
  "(if (and flag (boundp flag)) " +
  "(let ((was (symbol-value flag))) " +
  "(setf (symbol-value flag) nil) " +
  '(unwind-protect (asdf:load-system "slynk") ' +
  "(setf (symbol-value flag) was))) " +
  '(asdf:load-system "slynk")))';

/** The arguments that run each --eval form in order, quietly. */
function evalArgs(...forms: string[]): string[] {
  return [
    "--noinform",
    "--non-interactive",
    ...forms.flatMap((form) => ["--eval", form]),
  ];
}

/** Arguments that load clide, which prints its own announcement. */
export function clideArgs(): string[] {
  return evalArgs(REQUIRE_ASDF, '(asdf:load-system "clide")', "(clide:main)");
}

/**
 * Return the directory of the system definition FILE, with forward
 * slashes and a trailing one, which Lisp reads as a directory on every
 * platform.
 */
export function systemDirectory(file: string): string {
  const slashed = file.replace(/\\/g, "/");
  return slashed.slice(0, slashed.lastIndexOf("/") + 1);
}

/**
 * Arguments that load slynk, start its server on an ephemeral loopback
 * port that takes any number of connections, announce the port and
 * keep the process alive until its parent is gone. With SYSTEM, the
 * path of a slynk system definition, that slynk is loaded, as the one
 * clide is tested with, whatever the user's own systems offer. Its
 * directory goes on the ASDF central registry, and ocicl may not
 * download while slynk loads, so slynk is never installed into the
 * user's folder.
 */
export function slynkArgs(system?: string): string[] {
  const server = "(slynk:create-server :port 0 :dont-close t)";
  const register = system
    ? [
        `(push (pathname ${JSON.stringify(systemDirectory(system))}) ` +
          "asdf:*central-registry*)",
      ]
    : [];
  return evalArgs(
    REQUIRE_ASDF,
    ...register,
    LOAD_SLYNK,
    ANNOUNCE.replace("PORT", server),
    WATCH_PARENT,
  );
}

/**
 * Return the launch of clide from the extension, run from code/clide
 * so ocicl and ASDF resolve systems.
 */
export function clideLaunch(context: LaunchContext): LaunchOptions {
  return {
    command: context.lispCommand,
    args: clideArgs(),
    cwd: clideDirectory(context),
    log: context.log,
  };
}

/**
 * Return the launch of the slynk server for the user's code: run from
 * the workspace folder so the user's systems are found, else from
 * code/clide. SYSTEM is the slynk to load, if one is installed.
 */
export function slynkLaunch(
  context: LaunchContext,
  system?: string,
): LaunchOptions {
  return {
    command: context.lispCommand,
    args: slynkArgs(system),
    cwd: context.workspacePath ?? clideDirectory(context),
    log: context.log,
  };
}

/** Return the clide directory of the extension. */
export function clideDirectory(context: LaunchContext): string {
  return path.join(context.extensionPath, "code", "clide");
}
