import * as xmldom from "@xmldom/xmldom";

export type Element = xmldom.Element;

const BYTE_ORDER_MARK = /^\uFEFF/u;
const LINE_ENDING = /\r\n?/gu;
const MAX_NAMESPACES = 1000;
const MAX_QUOTES = 2000;
const MAX_DEPTH = 100;
const REPLACEMENT_WARNING = "Unicode replacement character detected";

/** Stops at all the parser reports, but for its warning about U+FFFD, a character as any other (receivedInvoice.R5). */
function stopParsing(level: string, message: string): void {
  if (level !== "warning" || !message.startsWith(REPLACEMENT_WARNING)) {
    xmldom.onWarningStopParsing();
  }
}

/** How many times `part` is in the text. It stops after `max`. */
function count(text: string, part: string, max: number): number {
  let found = 0;
  for (let at = text.indexOf(part); at !== -1 && found <= max; at = text.indexOf(part, at + 1)) {
    found += 1;
  }
  return found;
}

/** Whether the text is over a limit that keeps the parser fast (receivedInvoice.R5). */
function isHostile(text: string, maxTags: number): boolean {
  return (
    count(text, "<", maxTags) > maxTags ||
    count(text, "xmlns", MAX_NAMESPACES) > MAX_NAMESPACES ||
    text
      .split("<")
      .some(
        (part) =>
          part.length > MAX_QUOTES &&
          count(part, '"', MAX_QUOTES) + count(part, "'", MAX_QUOTES) > MAX_QUOTES,
      )
  );
}

/** Whether an element is inside too many others. */
function isDeep(root: Element): boolean {
  let level = [root];
  for (let depth = 0; depth < MAX_DEPTH; depth += 1) {
    level = level.flatMap((parent) => elementsIn(parent));
  }
  return level.length > 0;
}

/** The root element, or null for text that is not well-formed XML, has a DOCTYPE or is over a limit (receivedInvoice.R5). */
export function rootOf(text: string, maxTags: number): Element | null {
  if (isHostile(text, maxTags)) {
    return null;
  }
  try {
    // The parser knows only the five entities of XML itself, and it opens no address.
    const parser = new xmldom.DOMParser({
      onError: stopParsing,
      locator: false,
      // Those of XML 1.0. The parser's own are of XML 1.1, which also change U+0085, U+2028 and U+2029.
      normalizeLineEndings: (source: string) => source.replace(LINE_ENDING, "\n"),
    });
    const parsed = parser.parseFromString(text.replace(BYTE_ORDER_MARK, ""), "text/xml");
    const root = parsed.documentElement;
    return parsed.doctype !== null || root === null || isDeep(root) ? null : root;
  } catch {
    return null; // The errors of the parser quote the text, so none goes on.
  }
}

export function isNamed(element: Element, namespace: string, name: string): boolean {
  return element.namespaceURI === namespace && element.localName === name;
}

function elementsIn(parent: Element): Element[] {
  const found: Element[] = [];
  for (let node = parent.firstChild; node !== null; node = node.nextSibling) {
    if (node.nodeType === node.ELEMENT_NODE) {
      found.push(node as Element);
    }
  }
  return found;
}

/** The child elements with this namespace and name. */
export function childrenOf(parent: Element, namespace: string, name: string): Element[] {
  return elementsIn(parent).filter((element) => isNamed(element, namespace, name));
}

/** The element at a path of child names, all in one namespace, or null when a step is absent or comes twice. */
export function elementAt(
  from: Element | null,
  namespace: string,
  ...path: readonly string[]
): Element | null {
  return path.reduce<Element | null>((parent, name) => {
    const [found, second] = parent === null ? [] : childrenOf(parent, namespace, name);
    return found === undefined || second !== undefined ? null : found;
  }, from);
}

/** All the text and CDATA of an element, without comments, or null when it has a child element (receivedInvoice.R5). */
export function textOf(element: Element): string | null {
  return elementsIn(element).length > 0 ? null : element.textContent;
}
