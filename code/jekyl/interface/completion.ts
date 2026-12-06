import * as vscode from "vscode";
import { Ide } from "../ide";
import {
  Completion,
  DocumentSymbol,
  tidyDocumentation,
} from "../base/language";
import { Features } from "../reader/features";
import {
  contextAt,
  plainSymbols,
  rankSymbols,
  symbolBefore,
  wordsIn,
} from "../reader/completion";
import { packageAt } from "../reader/forms";

/** Where completions come from. */
type Mode = "slynk" | "document";

/** What slynk says a symbol is, most telling first. */
const KIND_ORDER: [string, vscode.CompletionItemKind][] = [
  ["macro", vscode.CompletionItemKind.Keyword],
  ["special-op", vscode.CompletionItemKind.Keyword],
  ["generic-fn", vscode.CompletionItemKind.Method],
  ["fn", vscode.CompletionItemKind.Function],
  ["cla", vscode.CompletionItemKind.Class],
  ["type", vscode.CompletionItemKind.TypeParameter],
  ["constant", vscode.CompletionItemKind.Constant],
  ["var", vscode.CompletionItemKind.Variable],
  ["pak", vscode.CompletionItemKind.Module],
];

/**
 * Return the item kind for KIND, slynk's classification of a symbol,
 * which may name several things separated by commas.
 */
export function itemKind(kind: string): vscode.CompletionItemKind {
  const kinds = kind.split(",");
  for (const [name, itemKind] of KIND_ORDER) {
    if (kinds.includes(name)) return itemKind;
  }
  return vscode.CompletionItemKind.Text;
}

/** What clide's reader says a symbol is, as an item kind. */
const DOCUMENT_KINDS: Record<string, vscode.CompletionItemKind> = {
  function: vscode.CompletionItemKind.Function,
  macro: vscode.CompletionItemKind.Keyword,
  generic: vscode.CompletionItemKind.Method,
  variable: vscode.CompletionItemKind.Variable,
  constant: vscode.CompletionItemKind.Constant,
  class: vscode.CompletionItemKind.Class,
  type: vscode.CompletionItemKind.TypeParameter,
  keyword: vscode.CompletionItemKind.EnumMember,
};

/** A completion item that remembers what to look up for its popup. */
class LispItem extends vscode.CompletionItem {
  /** The symbol to ask slynk about, or undefined for a local word. */
  symbol: string | undefined;
  packageName: string | undefined;
}

/**
 * Completes symbols as one types in Common Lisp files. The settings it
 * follows, read at each request:
 *
 *   vsclide.completion.enabled        switch it off
 *   vsclide.completion.mode           slynk, or document for the symbols
 *                                     of the file, which needs no Lisp
 *                                     image; clide's reader finds them,
 *                                     and until it is up the words of
 *                                     the file stand in
 *   vsclide.completion.limit          how many items at most
 *   vsclide.completion.documentation  arglist and docstring beside the
 *                                     highlighted item
 *
 * Whether it opens while one types or only on request (Ctrl+Space, or
 * Ctrl+Alt+I, the Emacs M-TAB, in the emacs key map) is the editor's
 * quick suggestions for the language, the user's to set; the extension
 * changes no settings of the user's.
 */
export class CompletionProvider implements vscode.CompletionItemProvider {
  /** The characters that open the list besides typing a name. */
  static readonly triggerCharacters = [":"];

  /** The symbols clide found, for the document version they are of. */
  private cached:
    | {
        uri: string;
        version: number;
        features: string;
        symbols: DocumentSymbol[];
      }
    | undefined;

  /** FEATURES are those of the connected image; they decide #+ and #-. */
  constructor(
    private readonly ide: Ide,
    private readonly features: Features,
  ) {}

  async provideCompletionItems(
    document: vscode.TextDocument,
    position: vscode.Position,
  ): Promise<vscode.CompletionList | undefined> {
    const config = vscode.workspace.getConfiguration("vsclide.completion");
    if (!config.get<boolean>("enabled", true)) return undefined;
    const text = document.getText();
    const offset = document.offsetAt(position);
    if (contextAt(text, offset) !== "code") return undefined;
    const typed = symbolBefore(text, offset);
    if (!typed) return undefined;

    const mode = config.get<Mode>("mode", "slynk");
    const limit = config.get<number>("limit", 100);
    const packageName = packageAt(text, offset);
    const range = new vscode.Range(document.positionAt(typed.start), position);
    const items =
      mode === "document"
        ? await this.fromDocument(document, typed.name, limit)
        : await this.fromSlynk(typed.name, packageName, limit);

    // The matches depend on what is typed, which is not always the
    // start of the label, so the list is asked for again as one types.
    return new vscode.CompletionList(
      items.map((item, index) => {
        item.range = range;
        item.filterText = typed.name;
        item.sortText = String(index).padStart(5, "0");
        item.packageName = packageName;
        return item;
      }),
      true,
    );
  }

  async resolveCompletionItem(
    item: vscode.CompletionItem,
  ): Promise<vscode.CompletionItem> {
    const lisp = item as LispItem;
    const config = vscode.workspace.getConfiguration("vsclide.completion");
    if (!lisp.symbol || !config.get<boolean>("documentation", true)) {
      return item;
    }
    const [arglist, documentation] = await Promise.all([
      this.ide.arglist(lisp.symbol, lisp.packageName).catch(() => undefined),
      this.ide
        .documentation(lisp.symbol, lisp.packageName)
        .catch(() => undefined),
    ]);
    const markdown = new vscode.MarkdownString();
    if (arglist) markdown.appendCodeblock(arglist, "commonlisp");
    if (documentation) {
      markdown.appendText(tidyDocumentation(documentation));
    }
    if (arglist || documentation) item.documentation = markdown;
    return item;
  }

  private async fromSlynk(
    prefix: string,
    packageName: string | undefined,
    limit: number,
  ): Promise<LispItem[]> {
    let completions: Completion[];
    try {
      completions = await this.ide.complete(prefix, packageName, limit);
    } catch {
      return [];
    }
    return completions.map((completion) => {
      const item = new LispItem(
        completion.label,
        itemKind(completion.kind),
      );
      item.detail = completion.kind;
      item.symbol = completion.label;
      return item;
    });
  }

  /**
   * The symbols of DOCUMENT, from clide's reader, once per version of
   * the text and set of features. While clide is not up, or cannot answer, the words of the
   * text stand in, and are not kept.
   */
  private async symbolsOf(
    document: vscode.TextDocument,
  ): Promise<DocumentSymbol[]> {
    const uri = document.uri.toString();
    const names = this.features.list;
    const features = (names ?? []).join(" ");
    const cached = this.cached;
    if (
      cached &&
      cached.uri === uri &&
      cached.version === document.version &&
      cached.features === features
    ) {
      return cached.symbols;
    }
    // Without an image the features are not known, and clide goes by its
    // own Lisp's.
    const symbols = await this.ide.documentSymbols(
      document.getText(),
      names,
    );
    if (!symbols) return plainSymbols(wordsIn(document.getText()));
    this.cached = { uri, version: document.version, features, symbols };
    return symbols;
  }

  private async fromDocument(
    document: vscode.TextDocument,
    prefix: string,
    limit: number,
  ): Promise<LispItem[]> {
    const symbols = rankSymbols(prefix, await this.symbolsOf(document), limit);
    return symbols.map((symbol) => {
      const item = new LispItem(
        symbol.name,
        DOCUMENT_KINDS[symbol.kind] ?? vscode.CompletionItemKind.Text,
      );
      item.detail =
        symbol.kind === "symbol" || symbol.kind === "keyword"
          ? "in this file"
          : `${symbol.kind} in this file`;
      return item;
    });
  }
}
