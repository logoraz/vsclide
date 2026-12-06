/*
 * Page breaks: the form feed that Lisp files use to divide a file into
 * sections, as the Emacs Lisp, Common Lisp and Scheme sources of GNU
 * and SBCL do. Emacs draws a line for each; the editor shows the bare
 * control character.
 */

/**
 * Return the numbers of the lines of TEXT, counted from zero, that begin
 * with a form feed: Emacs's page-delimiter, "^\f".
 */
export function pageBreakLines(text: string): number[] {
  const lines: number[] = [];
  let line = 0;
  let start = 0;
  while (start <= text.length) {
    if (text.charCodeAt(start) === 0x0c) lines.push(line);
    const newline = text.indexOf("\n", start);
    if (newline < 0) break;
    start = newline + 1;
    line++;
  }
  return lines;
}
