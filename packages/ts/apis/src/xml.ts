import * as xmldom from "@xmldom/xmldom";

export type Element = xmldom.Element;

const BYTE_ORDER_MARK = /^\uFEFF/u;
const LINE_ENDING = /\r\n?/gu;
const REPLACEMENT_WARNING = "Unicode replacement character detected";

/** Stops at all the parser reports, but for its warning about U+FFFD, a character as any other (receivedInvoice.R5). */
function stopParsing(level: string, message: string): void {
  if (level !== "warning" || !message.startsWith(REPLACEMENT_WARNING)) {
    xmldom.onWarningStopParsing();
  }
}

/** The root element, or null for text that is not well-formed XML or that has a DOCTYPE (receivedInvoice.R5). */
export function rootOf(text: string): Element | null {
  try {
    // The parser knows only the five entities of XML itself, and it opens no address.
    const parser = new xmldom.DOMParser({
      onError: stopParsing,
      locator: false,
      // Those of XML 1.0. The parser's own are of XML 1.1, which also change U+0085, U+2028 and U+2029.
      normalizeLineEndings: (source: string) => source.replace(LINE_ENDING, "\n"),
    });
    const parsed = parser.parseFromString(text.replace(BYTE_ORDER_MARK, ""), "text/xml");
    return parsed.doctype === null ? parsed.documentElement : null;
  } catch {
    return null; // The errors of the parser quote the text, so none goes on.
  }
}

export function isNamed(element: Element, namespace: string, name: string): boolean {
  return element.namespaceURI === namespace && element.localName === name;
}

/** The child elements with this namespace and name. */
export function childrenOf(parent: Element, namespace: string, name: string): Element[] {
  const found: Element[] = [];
  for (let node = parent.firstChild; node !== null; node = node.nextSibling) {
    if (node.nodeType === node.ELEMENT_NODE && isNamed(node as Element, namespace, name)) {
      found.push(node as Element);
    }
  }
  return found;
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
  for (let node = element.firstChild; node !== null; node = node.nextSibling) {
    if (node.nodeType === node.ELEMENT_NODE) {
      return null;
    }
  }
  return element.textContent;
}
