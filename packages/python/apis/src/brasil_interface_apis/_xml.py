# Copyright 2023-2026 Pietro Bondioli
"""XML read with expat, the parser of Python. It takes no DOCTYPE (receivedInvoice.R5)."""

import io
from typing import NoReturn
from xml.etree.ElementTree import Element, TreeBuilder
from xml.parsers import expat


def _refuse_doctype(*_: object) -> NoReturn:
    """Stop at a DOCTYPE, before any entity in it is read."""
    msg = "a DOCTYPE"
    raise ValueError(msg)


def root_of(text: str) -> Element | None:
    """Return the root, or None for text that is not well-formed or has a DOCTYPE.

    A tag is `<namespace> <name>`. It is read as UTF-8 whatever encoding it declares, and expat
    skips one byte order mark.
    """
    builder = TreeBuilder()
    parser = expat.ParserCreate("UTF-8", " ")
    parser.StartDoctypeDeclHandler = _refuse_doctype
    parser.StartElementHandler = builder.start
    parser.EndElementHandler = builder.end
    parser.CharacterDataHandler = builder.data
    try:
        parser.ParseFile(io.BytesIO(text.encode()))
    except (expat.ExpatError, ValueError):
        return None
    return builder.close()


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
