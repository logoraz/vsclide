/** A selection, as the lines it covers and the column it ends in. */
export interface Extent {
  startLine: number;
  endLine: number;
  endCharacter: number;
}

/**
 * Return the last line that commenting or uncommenting the selection
 * EXTENT changes, which is where the cursor goes, at the start of it.
 * A selection that ends in column 0 leaves its last line out, as the
 * editor's comment command does.
 */
export function lastLine(extent: Extent): number {
  const { startLine, endLine, endCharacter } = extent;
  return endLine > startLine && endCharacter === 0 ? endLine - 1 : endLine;
}

/**
 * Return the offset the cursor goes to once a selection that ended at
 * END, in BEFORE, has had its block comment toggled, AFTER being the text
 * then. What the toggle inserts or removes lies before or at END, so the
 * end of the selection moves by the change in length: after the closing
 * delimiter when commenting, and after the content when uncommenting.
 */
export function blockEnd(end: number, before: string, after: string): number {
  return end + after.length - before.length;
}
