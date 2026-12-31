<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

use Dom\Element;
use Dom\XMLDocument;

/** XML read with libxml, the parser of PHP. It takes no DOCTYPE (receivedInvoice.R5). */
final class Xml
{
    /**
     * The root, or null for text that is not well-formed or has a DOCTYPE. The text is read as UTF-8 whatever encoding it
     * declares, and libxml skips one byte order mark.
     */
    public static function rootOf(#[\SensitiveParameter] string $text): ?Element
    {
        $before = \libxml_use_internal_errors(true);
        \libxml_clear_errors();
        try {
            if ($text === '' || !self::startsWithElement($text)) {
                return null;
            }
            // Without PARSEHUGE a long docZip would make the whole reply unreadable. It also lifts the limits on entities,
            // so it comes only after the look for a DOCTYPE.
            $root = XMLDocument::createFromString($text, \LIBXML_NONET | \LIBXML_PARSEHUGE, 'UTF-8')->documentElement;

            // PHP takes a prefix with no namespace, and libxml calls it an error.
            return \array_any(\libxml_get_errors(), static fn(\LibXMLError $e): bool => $e->level > \LIBXML_ERR_WARNING) ? null : $root;
        } catch (\DOMException) {
            return null;
        } finally {
            \libxml_clear_errors();
            \libxml_use_internal_errors($before);
        }
    }

    /** Whether an element comes before any DOCTYPE. The limits of libxml hold here, so a hostile DOCTYPE costs little. */
    private static function startsWithElement(#[\SensitiveParameter] string $text): bool
    {
        $reader = \XMLReader::fromString($text, 'UTF-8', \LIBXML_NONET);
        while ($reader->read()) {
            if ($reader->nodeType === \XMLReader::ELEMENT || $reader->nodeType === \XMLReader::DOC_TYPE) {
                return $reader->nodeType === \XMLReader::ELEMENT;
            }
        }

        return false;
    }

    /**
     * The child elements with this namespace and name.
     *
     * @return list<Element>
     */
    public static function childrenOf(#[\SensitiveParameter] Element $parent, string $namespace, string $name): array
    {
        $found = [];
        for ($child = $parent->firstElementChild; $child !== null; $child = $child->nextElementSibling) {
            if ($child->localName === $name && $child->namespaceURI === $namespace) {
                $found[] = $child;
            }
        }

        return $found;
    }

    /** The element at a path of names, or null when a step is absent or comes twice. */
    public static function elementAt(#[\SensitiveParameter] ?Element $start, string $namespace, string ...$path): ?Element
    {
        foreach ($path as $name) {
            $children = $start === null ? [] : self::childrenOf($start, $namespace, $name);
            $start = \count($children) === 1 ? $children[0] : null;
        }

        return $start;
    }

    /** The text and CDATA of an element, without comments, or null when it has a child element. */
    public static function textOf(#[\SensitiveParameter] Element $element): ?string
    {
        return $element->firstElementChild === null ? (string) $element->textContent : null;
    }
}
