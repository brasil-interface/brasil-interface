import 'package:xml/xml.dart'
    show XmlDefaultEntityMapping, XmlException, XmlParserException;
import 'package:xml/xml_events.dart';

/// An element of an XML text, read by `package:xml` (receivedInvoice.R5).
/// Elements are found by their namespace and name.
final class Element {
  new _(this._start);

  final XmlStartElementEvent _start;
  final List<String> _text = [];
  final List<Element> _children = [];

  /// Whether it has this namespace and name.
  bool isNamed(String namespace, String name) =>
      _start.localName == name && _start.namespaceUri == namespace;

  /// The value of an attribute with no namespace, or null.
  String? attribute(String name) => _start.getAttribute(name);

  /// All its text and CDATA together, without comments. Empty when it has a
  /// child element.
  String get text => _children.isEmpty ? _text.join() : '';

  /// The child elements with this namespace and name.
  List<Element> children(String namespace, String name) => [
    for (final child in _children)
      if (child.isNamed(namespace, name)) child,
  ];

  /// The element at a path of child names, or null when a step is absent or
  /// comes twice.
  Element? at(String namespace, List<String> path) {
    Element? found = this;
    for (final name in path) {
      final named = found!.children(namespace, name);
      if (named.length != 1) return null;
      found = named.single;
    }
    return found;
  }
}

// What an honest text never reaches, and a hostile one needs to take minutes.
const _maxNamespaces = 1000;
const _maxQuotes = 2000;
const _maxDepth = 100;

/// The root element of [text], or null for a text that is not well-formed, has
/// a DOCTYPE, or is over a limit: [maxTags] is how many `<` it may have. One
/// U+FEFF at its start is skipped.
Element? parseXml(String text, {required int maxTags}) {
  if (!_isWithinLimits(text, maxTags)) return null;
  final events = parseEvents(
    text.startsWith('\uFEFF') ? text.substring(1) : text,
    entityMapping: const _Entities(),
    validateNesting: true,
    validateNamespace: true,
    validateDocument: true,
    validateAttributes: true,
    withNamespace: true,
  );
  Element? root;
  final open = <Element>[];
  try {
    for (final event in events) {
      switch (event) {
        case XmlDoctypeEvent():
          return null;
        case XmlStartElementEvent():
          if (open.length == _maxDepth) return null;
          final element = Element._(event);
          open.lastOrNull?._children.add(element);
          root ??= element;
          if (!event.isSelfClosing) open.add(element);
        case XmlEndElementEvent():
          open.removeLast();
        case XmlTextEvent(:final value) when open.isNotEmpty:
          open.last._text.add(value);
        case XmlCDATAEvent(:final value) when open.isNotEmpty:
          open.last._text.add(value);
        // The parser takes both around the root, where XML has only spaces.
        case XmlTextEvent(:final value) when _spaces.hasMatch(value):
          break;
        case XmlTextEvent() || XmlCDATAEvent():
          return null;
      }
    }
  } on XmlException {
    return null;
  }
  return root;
}

/// Counts in the text itself, before the parser reads it, wherever they are.
bool _isWithinLimits(String text, int maxTags) {
  if (!_hasAtMost(maxTags, '<', text) ||
      !_hasAtMost(_maxNamespaces, 'xmlns', text)) {
    return false;
  }
  var quotes = 0; // from one `<` to the next
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x3c) quotes = 0;
    if (unit == 0x22 || unit == 0x27) quotes++;
    if (quotes > _maxQuotes) return false;
  }
  return true;
}

bool _hasAtMost(int most, String mark, String text) =>
    mark.allMatches(text).skip(most).isEmpty;

final RegExp _spaces = RegExp(r'^[ \t\r\n]*$');

/// The five entities of XML and the characters by number. The parser would keep
/// any other entity as text.
final class _Entities extends XmlDefaultEntityMapping {
  const new() : super.xml();

  @override
  String decodeEntity(String input) =>
      super.decodeEntity(input) ?? (throw XmlParserException('unknown entity'));
}
