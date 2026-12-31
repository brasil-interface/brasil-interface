//! The tree of an XML text, read by `roxmltree` (`receivedInvoice.R5`). Elements are found by their namespace and name.

use roxmltree::{Document, Node};

const BYTE_ORDER_MARK: char = '\u{feff}';

/// The tree, or none for a text that is not well-formed or has a DOCTYPE. The text is UTF-8, whatever encoding it
/// declares, and one U+FEFF at its start is skipped.
pub fn parse(text: &str) -> Option<Document<'_>> {
    let text = text.strip_prefix(BYTE_ORDER_MARK).unwrap_or(text);
    // The parser would skip a second one.
    if text.starts_with(BYTE_ORDER_MARK) {
        return None;
    }
    Document::parse(text).ok()
}

/// The child elements with this namespace and name.
pub fn children<'a, 'input>(
    of: Node<'a, 'input>,
    namespace: &'static str,
    name: &'static str,
) -> impl Iterator<Item = Node<'a, 'input>> {
    of.children()
        .filter(move |child| child.has_tag_name((namespace, name)))
}

/// The element at a path of child names, or none when a step is absent or comes twice.
pub fn at<'a, 'input>(
    start: Option<Node<'a, 'input>>,
    namespace: &'static str,
    path: &[&'static str],
) -> Option<Node<'a, 'input>> {
    path.iter().try_fold(start?, |node, name| {
        let mut found = children(node, namespace, name);
        found.next().filter(|_| found.next().is_none())
    })
}

/// All the text and CDATA of an element together, without comments. None when it is empty or has a child element.
pub fn text_of(element: Node<'_, '_>) -> Option<String> {
    if element.children().any(|child| child.is_element()) {
        return None;
    }
    let parts = element.children().filter(Node::is_text);
    Some(parts.filter_map(|part| part.text()).collect::<String>()).filter(|text| !text.is_empty())
}
