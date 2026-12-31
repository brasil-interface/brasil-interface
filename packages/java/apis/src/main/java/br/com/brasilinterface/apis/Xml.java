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

  private Xml() {}

  /**
   * The root, or null for text that is not well-formed or has a DOCTYPE. The encoding the text
   * declares does not count, and one byte order mark is skipped.
   */
  static @Nullable Element rootOf(String text) {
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
      return builder.parse(new InputSource(new StringReader(source))).getDocumentElement();
    } catch (ParserConfigurationException | SAXException | IOException e) {
      return null;
    }
  }

  /** Whether the element has this namespace and name. */
  static boolean isNamed(Element element, String namespace, String name) {
    return namespace.equals(element.getNamespaceURI()) && name.equals(element.getLocalName());
  }

  /** The child elements with this namespace and name. */
  static List<Element> childrenOf(Element parent, String namespace, String name) {
    List<Element> found = new ArrayList<>();
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element child && isNamed(child, namespace, name)) {
        found.add(child);
      }
    }
    return found;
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
