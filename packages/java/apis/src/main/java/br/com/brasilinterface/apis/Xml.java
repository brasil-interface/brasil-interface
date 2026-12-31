package br.com.brasilinterface.apis;

import java.io.IOException;
import java.io.StringReader;
import java.util.ArrayList;
import java.util.List;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import org.jspecify.annotations.Nullable;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.xml.sax.InputSource;
import org.xml.sax.SAXException;
import org.xml.sax.helpers.DefaultHandler;

/** XML read with the parser of the JDK. It takes no DOCTYPE (receivedInvoice.R5). */
final class Xml {
  private static final String BYTE_ORDER_MARK = "\uFEFF"; // the BOM

  private static final int MAX_NAMESPACES = 1000;
  private static final int MAX_QUOTES = 2000;
  private static final int MAX_DEPTH = 100;

  private Xml() {}

  /** Whether the text is over a limit that keeps the parser fast (receivedInvoice.R5). */
  private static boolean isHostile(String text, int maxTags) {
    int tags = 0;
    int quotes = 0;
    int namespaces = 0;
    for (int i = 0; i < text.length(); i++) {
      char each = text.charAt(i);
      if (each == '<') {
        tags++;
        quotes = 0;
      } else if (each == '"' || each == '\'') {
        quotes++;
      } else if (text.startsWith("xmlns", i)) {
        namespaces++;
      }
      if (tags > maxTags || quotes > MAX_QUOTES || namespaces > MAX_NAMESPACES) {
        return true;
      }
    }
    return false;
  }

  /** Whether an element is inside too many others. Not recursive, as it may be deep. */
  private static boolean isDeep(Element root) {
    List<Element> level = List.of(root);
    for (int depth = 0; depth < MAX_DEPTH; depth++) {
      level = level.stream().flatMap(parent -> elementsIn(parent).stream()).toList();
    }
    return !level.isEmpty();
  }

  /**
   * The root, or null for text that is not well-formed, has a DOCTYPE or is over a limit. The
   * encoding the text declares does not count, and one byte order mark is skipped.
   */
  static @Nullable Element rootOf(String text, int maxTags) {
    if (isHostile(text, maxTags)) {
      return null;
    }
    String source = text.startsWith(BYTE_ORDER_MARK) ? text.substring(1) : text;
    // The parser of the JDK itself, not another one that is on the class path.
    DocumentBuilderFactory factory = DocumentBuilderFactory.newDefaultNSInstance();
    try {
      factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
      DocumentBuilder builder = factory.newDocumentBuilder();
      // The default handler prints the error, which quotes the text (receivedInvoice.R10).
      builder.setErrorHandler(new DefaultHandler());
      Element root = builder.parse(new InputSource(new StringReader(source))).getDocumentElement();
      return isDeep(root) ? null : root;
    } catch (ParserConfigurationException | SAXException | IOException e) {
      return null;
    }
  }

  /** Whether the element has this namespace and name. */
  static boolean isNamed(Element element, String namespace, String name) {
    return namespace.equals(element.getNamespaceURI()) && name.equals(element.getLocalName());
  }

  private static List<Element> elementsIn(Element parent) {
    List<Element> found = new ArrayList<>();
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element child) {
        found.add(child);
      }
    }
    return found;
  }

  /** The child elements with this namespace and name. */
  static List<Element> childrenOf(Element parent, String namespace, String name) {
    return elementsIn(parent).stream().filter(child -> isNamed(child, namespace, name)).toList();
  }

  /** The element at a path of names, or null when a step is absent or comes twice. */
  static @Nullable Element elementAt(@Nullable Element start, String namespace, String... path) {
    Element found = start;
    for (String name : path) {
      List<Element> children = found == null ? List.of() : childrenOf(found, namespace, name);
      found = children.size() == 1 ? children.get(0) : null;
    }
    return found;
  }

  /** The text and CDATA of an element, or null when it has a child element. */
  static @Nullable String textOf(Element element) {
    for (Node node = element.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element) {
        return null;
      }
    }
    return element.getTextContent();
  }
}
