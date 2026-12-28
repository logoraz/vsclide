/**
 * Return the names of the systems that the ASDF system definition file
 * with the text TEXT defines, in order. It looks for defsystem forms,
 * with or without a package prefix, and reads the name as a keyword, an
 * uninterned symbol or a string. Comments are ignored. A system named
 * by anything else, say a computed name, is not found.
 */
export function systemsIn(text: string): string[] {
  const plain = text.replace(/#\|[\s\S]*?\|#/g, "").replace(/;[^\n]*/g, "");
  const pattern =
    /\(\s*(?:[\w./-]+:{1,2})?defsystem\s+(?:#?:([^\s()"]+)|"([^"]+)")/gi;
  const names: string[] = [];
  for (const match of plain.matchAll(pattern)) {
    const name = (match[1] ?? match[2]).toLowerCase();
    if (!names.includes(name)) names.push(name);
  }
  return names;
}
