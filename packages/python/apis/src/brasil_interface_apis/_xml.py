# Copyright 2023-2026 Pietro Bondioli
"""XML read with expat, the parser of Python. It takes no DOCTYPE (receivedInvoice.R5)."""

import io
from typing import Final, NoReturn
from xml.etree.ElementTree import Element, TreeBuilder
from xml.parsers import expat

_MAX_NAMESPACES: Final = 1000
_MAX_QUOTES: Final = 2000
_MAX_DEPTH: Final = 100
_MAX_NAMESPACE: Final = 256


def _is_hostile(text: str, max_tags: int) -> bool:
    """Return whether a text is over a limit that keeps the parser fast (receivedInvoice.R5)."""
    if text.count("<") > max_tags or text.count("xmlns") > _MAX_NAMESPACES:
        return True
    return any(
        part.count('"') + part.count("'") > _MAX_QUOTES
        for part in text.split("<")
        if len(part) > _MAX_QUOTES
    )


def _is_deep(root: Element) -> bool:
    """Return whether an element is inside too many others. Not recursive, as it may be deep."""
    level = [root]
    for _ in range(_MAX_DEPTH):
        level = [child for parent in level for child in parent]
    return bool(level)


def _refuse_doctype(*_: object) -> NoReturn:
    """Stop at a DOCTYPE, before any entity in it is read."""
    msg = "a DOCTYPE"
    raise ValueError(msg)


def _refuse_long_namespace(_prefix: str | None, uri: str | None) -> None:
    """Stop at a long namespace: expat copies it into the name of each element and attribute."""
    if uri is not None and len(uri) > _MAX_NAMESPACE:
        msg = "a namespace too long"
        raise ValueError(msg)


def root_of(text: str, max_tags: int) -> Element | None:
    """Return the root, or None for text not well-formed, with a DOCTYPE or over a limit (R5).

    A tag is `<namespace> <name>`. It is read as UTF-8 whatever encoding it declares, and expat
    skips one byte order mark.
    """
    if _is_hostile(text, max_tags):
        return None
    builder = TreeBuilder()
    parser = expat.ParserCreate("UTF-8", " ")
    parser.StartDoctypeDeclHandler = _refuse_doctype
    parser.StartNamespaceDeclHandler = _refuse_long_namespace
    parser.StartElementHandler = builder.start
    parser.EndElementHandler = builder.end
    parser.CharacterDataHandler = builder.data
    try:
        parser.ParseFile(io.BytesIO(text.encode()))
    except (expat.ExpatError, ValueError):
        return None
    root = builder.close()
    return None if _is_deep(root) else root


def children_of(parent: Element, namespace: str, name: str) -> list[Element]:
    """Return the child elements with this namespace and name."""
    tag = f"{namespace} {name}"
    return [child for child in parent if child.tag == tag]


def element_at(start: Element | None, namespace: str, *path: str) -> Element | None:
    """Return the element at a path of names, or None when a step is absent or comes twice."""
    found = start
    for name in path:
        children = [] if found is None else children_of(found, namespace, name)
        found = children[0] if len(children) == 1 else None
    return found


def text_of(element: Element) -> str | None:
    """Return the text and CDATA of an element, or None when it has a child element."""
    return None if len(element) else element.text or ""
