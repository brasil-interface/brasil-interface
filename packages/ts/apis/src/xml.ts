import * as xmldom from "@xmldom/xmldom";

export type Element = xmldom.Element;

const BYTE_ORDER_MARK = /^\uFEFF/u;

/** The root element, or null for text that is not well-formed XML or that has a DOCTYPE (receivedInvoice.R5). */
export function rootOf(text: string): Element | null {
  try {
    // The parser knows only the five entities of XML itself, and it opens no address.
    const parser = new xmldom.DOMParser({ onError: xmldom.onWarningStopParsing, locator: false });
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

/** The element at a path of child names, all in one namespace, or null. */
export function elementAt(
  from: Element | null,
  namespace: string,
  ...path: readonly string[]
): Element | null {
  return path.reduce<Element | null>(
    (parent, name) => (parent === null ? null : (childrenOf(parent, namespace, name)[0] ?? null)),
    from,
  );
}
