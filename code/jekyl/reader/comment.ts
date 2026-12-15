/** A selection, as the lines it covers and the column it ends in. */
export interface Extent {
  startLine: number;
  endLine: number;
  endCharacter: number;
}

/** Where the cursor goes: the start or, with END, the end of LINE. */
export interface Landing {
  line: number;
  end: boolean;
}

/**
 * Return where the cursor goes once the lines of EXTENT have been
 * commented or uncommented. For one line, or for none selected, it is
 * the start of the line. For a block of lines it is the end of the last
 * of them. A selection that ends in column 0 leaves its last line out,
 * as the editor's comment command does.
 */
export function landing(extent: Extent): Landing {
  const { startLine, endLine, endCharacter } = extent;
  const last =
    endLine > startLine && endCharacter === 0 ? endLine - 1 : endLine;
  return last > startLine
    ? { line: last, end: true }
    : { line: startLine, end: false };
}
