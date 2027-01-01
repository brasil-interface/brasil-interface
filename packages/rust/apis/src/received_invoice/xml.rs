//! The tree of an XML text, read by `roxmltree` (`receivedInvoice.R5`). Elements are found by their namespace and name.

use roxmltree::{Document, Node};

const BYTE_ORDER_MARK: char = '\u{feff}';

// What keeps a hostile text from taking minutes (`receivedInvoice.R5`).
const MAX_NAMESPACES: usize = 1000;
const MAX_QUOTES: usize = 2000;
const MAX_DEPTH: usize = 100;

/// Whether a text is over a limit. It counts in the text itself, before the parser reads it.
fn is_hostile(text: &str, max_tags: usize) -> bool {
    text.matches('<').count() > max_tags
        || text.matches("xmlns").count() > MAX_NAMESPACES
        || text
            .split('<')
            .any(|part| part.len() > MAX_QUOTES && part.matches(['"', '\'']).count() > MAX_QUOTES)
}

/// Whether an element is inside too many others.
fn is_deep(tree: &Document<'_>) -> bool {
    let mut level = vec![tree.root_element()];
    for _ in 0..MAX_DEPTH {
        let below = level.iter().flat_map(Node::children);
        level = below.filter(Node::is_element).collect();
    }
    !level.is_empty()
}

/// The tree, or none for a text that is not well-formed, has a DOCTYPE, or is over a limit: more than `max_tags` `<`
/// is one. The text is UTF-8, whatever encoding it declares, and one U+FEFF at its start is skipped.
pub fn parse(text: &str, max_tags: usize) -> Option<Document<'_>> {
    let text = text.strip_prefix(BYTE_ORDER_MARK).unwrap_or(text);
    // The parser would skip a second one.
    if text.starts_with(BYTE_ORDER_MARK) || is_hostile(text, max_tags) {
        return None;
    }
    Document::parse(text).ok().filter(|tree| !is_deep(tree))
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

/// The value of an attribute without a prefix. `Node::attribute` would take one of any namespace.
pub fn attribute<'a>(of: Node<'a, '_>, name: &str) -> Option<&'a str> {
    of.attributes()
        .find(|found| found.namespace().is_none() && found.name() == name)
        .map(|found| found.value())
}

/// All the text and CDATA of an element together, without comments. None when it is empty or has a child element.
pub fn text_of(element: Node<'_, '_>) -> Option<String> {
    if element.children().any(|child| child.is_element()) {
        return None;
    }
    let parts = element.children().filter(Node::is_text);
    Some(parts.filter_map(|part| part.text()).collect::<String>()).filter(|text| !text.is_empty())
}
