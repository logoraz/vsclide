import * as vscode from "vscode";
import { Ide } from "../ide";
import { Session } from "../base/session";
import { Features } from "../reader/features";
import { packageAt, scanForms } from "../reader/forms";
import { Span, byLine, scan } from "../reader/highlight";
import { IndentRules } from "../reader/indent-rules";
import {
  ReaderToken,
  TOKEN_TYPES,
  TYPE_CANDIDATE,
  layered,
} from "../reader/tokens";

/** Milliseconds to wait for more rules before coloring again. */
const SETTLE = 150;

/**
 * Colors what the grammar cannot know, with semantic tokens. While
 * clide runs its reader says what each part of a file is (definitions,
 * parameters and where they are used, calls, comments, strings) and the
 * running Lisp adds to that: calls to macros it has loaded are colored
 * as macros, and forms that `#+` and `#-` remove for this image as
 * comments. Without clide the scan of reader/highlight.ts gives the macros
 * and the suppressed forms alone, and the grammar the rest. All follow
 * the image: loading a macro, or a change of *features*, recolors the
 * open files.
 */
export class Highlighting implements vscode.DocumentSemanticTokensProvider {
  /** The features of the connected image; a fallback when none. */
  readonly features = new Features();

  readonly legend = new vscode.SemanticTokensLegend([...TOKEN_TYPES]);

  /** The reader's tokens, for the version of the text they are of. */
  private cached:
    | { uri: string; version: number; features: string; tokens: ReaderToken[] }
    | undefined;

  private readonly changed = new vscode.EventEmitter<void>();
  private timer: NodeJS.Timeout | undefined;

  readonly onDidChangeSemanticTokens = this.changed.event;

  /**
   * Bracket pair coloring paints over a token's color, so the
   * suppressed forms are also dimmed by a decoration, which wins. The
   * color is that of comments in the defaults.
   */
  private readonly dim = vscode.window.createTextEditorDecorationType({
    textDecoration: "none; color: #707070 !important;",
  });

  /**
   * The suppressed spans of each open file, from the very tokens that
   * color it, so the dimming and the color never disagree.
   */
  private readonly dimmed = new Map<
    string,
    { version: number; spans: Span[] }
  >();

  /**
   * RULES are those the Lisp has reported; see Indentation. SESSION is
   * clide's, whose start the open files are colored again for.
   */
  constructor(
    private readonly ide: Ide,
    private readonly rules: IndentRules,
    private readonly session: Session,
  ) {}

  /** Listen to the image, and return what to dispose of. */
  register(): vscode.Disposable[] {
    this.dimAll();
    return [
      this.changed,
      this.dim,
      vscode.window.onDidChangeVisibleTextEditors(() => this.dimAll()),
      vscode.workspace.onDidCloseTextDocument((document) => {
        this.dimmed.delete(document.uri.toString());
      }),
      new vscode.Disposable(() => clearTimeout(this.timer)),
      // Files open before clide is up were colored without its reader.
      new vscode.Disposable(
        this.session.onState((state) => {
          if (state === "ready") this.refresh();
        }),
      ),
      new vscode.Disposable(
        this.ide.onEvent((event) => {
          if (event.type === "connected") {
            this.images.set(event.connectionId, event.info.features ?? []);
          } else if (event.type === "features") {
            this.images.set(event.connectionId, event.features);
          } else if (event.type === "disconnected") {
            this.images.delete(event.connectionId);
          } else if (
            event.type === "loaded" ||
            event.type === "replValues" ||
            event.type === "replAborted"
          ) {
            // Code loaded may define types the open files name, whether
            // from the editor or typed at a REPL.
            this.refresh();
          }
          if (
            event.type === "connected" ||
            event.type === "features" ||
            event.type === "disconnected" ||
            event.type === "indentation" ||
            event.type === "active"
          ) {
            this.follow();
          }
        }),
      ),
      vscode.workspace.onDidChangeConfiguration((change) => {
        if (change.affectsConfiguration("vsclide.highlighting")) {
          this.refresh();
        }
      }),
    ];
  }

  /**
   * The names the image has said are types, as connection, package and
   * lower case name. A name it said is none is asked again, as loading
   * code can make it one.
   */
  private readonly known = new Set<string>();

  /** The key of NAME in PACKAGENAME for the active connection. */
  private typeKey(name: string, packageName: string | undefined): string {
    const id = this.ide.active?.id;
    return [id, packageName ?? "", name.toLowerCase()].join("\0");
  }

  /**
   * Ask the image which of the type candidates of TOKENS it knows as
   * types, those not yet known, together by package; with no image
   * none is. A failed answer leaves the names undrawn.
   */
  private async resolveTypes(
    text: string,
    tokens: ReaderToken[],
  ): Promise<void> {
    if (!this.ide.active) return;
    const scan = scanForms(text);
    const asked = new Map<string | undefined, Set<string>>();
    for (const { start, end, type } of tokens) {
      if (type !== TYPE_CANDIDATE) continue;
      const packageName = packageAt(text, start, scan);
      const name = text.slice(start, end);
      if (this.known.has(this.typeKey(name, packageName))) continue;
      const names = asked.get(packageName) ?? new Set<string>();
      names.add(name);
      asked.set(packageName, names);
    }
    for (const [packageName, names] of asked) {
      const list = [...names];
      try {
        const flags = await this.ide.types(list, packageName);
        list.forEach((name, index) => {
          if (flags[index]) this.known.add(this.typeKey(name, packageName));
        });
      } catch {
        // The image is busy or gone; the names stay undrawn.
      }
    }
  }

  /** The features each connection's image reported, by connection id. */
  private readonly images = new Map<number, string[]>();

  /**
   * Take the features of the active connection, as the editor follows
   * that image, and color the open files again.
   */
  private follow(): void {
    const id = this.ide.active?.id;
    const names = id === undefined ? undefined : this.images.get(id);
    this.features.clear();
    if (names) this.features.set(names);
    this.refresh();
  }

  /** Ask for the open files to be colored again, soon. */
  private refresh(): void {
    this.known.clear();
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.changed.fire(), SETTLE);
  }

  /** Dim the suppressed forms of every visible Lisp editor. */
  dimAll(): void {
    for (const editor of vscode.window.visibleTextEditors) {
      this.dimEditor(editor);
    }
  }

  /**
   * Dim the suppressed forms of EDITOR as the last tokens of its file
   * said; leave it be when the text has moved on since, as the tokens
   * for the new text are on their way.
   */
  private dimEditor(editor: vscode.TextEditor): void {
    const { document } = editor;
    if (document.languageId !== "commonlisp") return;
    const kept = this.dimmed.get(document.uri.toString());
    if (kept && kept.version !== document.version) return;
    const ranges = (kept?.spans ?? []).map(
      (span) =>
        new vscode.Range(
          document.positionAt(span.start),
          document.positionAt(span.end),
        ),
    );
    editor.setDecorations(this.dim, ranges);
  }

  /** Remember the suppressed SPANS of DOCUMENT and dim them. */
  private keep(document: vscode.TextDocument, spans: Span[]): void {
    this.dimmed.set(document.uri.toString(), {
      version: document.version,
      spans: spans.filter((span) => span.kind === "suppressed"),
    });
    for (const editor of vscode.window.visibleTextEditors) {
      if (editor.document === document) this.dimEditor(editor);
    }
  }

  /**
   * The reader's tokens of DOCUMENT, once per version of the text and
   * set of features, or undefined when clide cannot give them.
   */
  private async readerTokens(
    document: vscode.TextDocument,
  ): Promise<ReaderToken[] | undefined> {
    const names = this.features.list;
    const features = (names ?? []).join(" ");
    const uri = document.uri.toString();
    const cached = this.cached;
    if (
      cached &&
      cached.uri === uri &&
      cached.version === document.version &&
      cached.features === features
    ) {
      return cached.tokens;
    }
    const tokens = await this.ide.documentTokens(
      document.getText(),
      names,
      document.languageId,
    );
    if (tokens) {
      this.cached = { uri, version: document.version, features, tokens };
    }
    return tokens;
  }

  /**
   * Return the semantic tokens of DOCUMENT, a file of a dialect other
   * than Common Lisp, built in BUILDER. Only clide's reader colors it:
   * there is no image to ask about macros or types, and no features. It
   * has no tokens until clide runs; the grammar colors it meanwhile.
   */
  private async otherDialect(
    document: vscode.TextDocument,
    builder: vscode.SemanticTokensBuilder,
  ): Promise<vscode.SemanticTokens> {
    const text = document.getText();
    const tokens = await this.readerTokens(document);
    if (tokens) {
      const spans = layered(text, tokens, {
        isMacro: () => false,
        suppressed: false,
      });
      for (const piece of byLine(text, spans)) {
        builder.push(
          piece.line,
          piece.char,
          piece.length,
          TOKEN_TYPES.indexOf(piece.kind),
        );
      }
    }
    return builder.build();
  }

  async provideDocumentSemanticTokens(
    document: vscode.TextDocument,
  ): Promise<vscode.SemanticTokens> {
    const config = vscode.workspace.getConfiguration("vsclide.highlighting");
    const macros = config.get<boolean>("loadedMacros", true);
    const suppressed = config.get<boolean>("suppressedForms", true);
    const reader = config.get<boolean>("reader", true);
    const builder = new vscode.SemanticTokensBuilder(this.legend);
    const text = document.getText();
    if (document.languageId !== "commonlisp") {
      return this.otherDialect(document, builder);
    }
    const tokens = reader ? await this.readerTokens(document) : undefined;
    let spans: Span[];
    if (tokens) {
      await this.resolveTypes(text, tokens);
      const scan = scanForms(text);
      spans = layered(text, tokens, {
        isType: (name, start) =>
          this.known.has(this.typeKey(name, packageAt(text, start, scan))),
        isMacro: (name) => macros && this.rules.hasLive(name),
        // What #+ and #- remove is only known once an image has said.
        suppressed: suppressed && this.features.known,
      });
    } else if (!macros && !suppressed) {
      this.keep(document, []);
      return builder.build();
    } else {
      spans = scan(
        text,
        (name) => macros && this.rules.hasLive(name),
        this.features,
      ).filter((span) => suppressed || span.kind === "macro");
    }
    this.keep(document, spans);
    for (const piece of byLine(text, spans)) {
      builder.push(
        piece.line,
        piece.char,
        piece.length,
        TOKEN_TYPES.indexOf(piece.kind),
      );
    }
    return builder.build();
  }
}
