<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

use Dom\Element;
use Dom\XMLDocument;
use Dom\XPath;

/** XML read with libxml, the parser of PHP. It takes no DOCTYPE (receivedInvoice.R5). */
final class Xml
{
    /** Over one of these a text could take minutes, so it is not read. A document has its own limit of `<` (receivedInvoice.R5). */
    private const MAX_TAGS = 1000;
    private const MAX_NAMESPACES = 1000;
    private const MAX_QUOTES = 2000;
    private const MAX_DEPTH = 100;

    /**
     * The root, or null for text that is not well-formed, has a DOCTYPE or is over a limit. The text is read as UTF-8 whatever encoding it
     * declares, and libxml skips one byte order mark.
     */
    public static function rootOf(#[\SensitiveParameter] string $text, int $maxTags = self::MAX_TAGS): ?Element
    {
        $before = \libxml_use_internal_errors(true);
        \libxml_clear_errors();
        try {
            if ($text === '' || self::isHostile($text, $maxTags) || !self::startsWithElement($text)) {
                return null;
            }
            // Without PARSEHUGE a long docZip would make the whole reply unreadable. It also lifts the limits on entities,
            // so it comes only after the look for a DOCTYPE.
            $document = XMLDocument::createFromString($text, \LIBXML_NONET | \LIBXML_PARSEHUGE, 'UTF-8');
            // PHP takes a prefix with no namespace, and libxml calls it an error.
            $refused = \array_any(\libxml_get_errors(), static fn(\LibXMLError $e): bool => $e->level > \LIBXML_ERR_WARNING);

            return $refused || self::isDeep($document) ? null : $document->documentElement;
        } catch (\DOMException) {
            return null;
        } finally {
            \libxml_clear_errors();
            \libxml_use_internal_errors($before);
        }
    }

    /** Whether a text is over a limit. It makes no copy: the text may have 16 MiB (receivedInvoice.R5). */
    private static function isHostile(#[\SensitiveParameter] string $text, int $maxTags): bool
    {
        if (\substr_count($text, '<') > $maxTags || \substr_count($text, 'xmlns') > self::MAX_NAMESPACES) {
            return true;
        }
        for ($at = 0; $at < \strlen($text); $at += $size) {
            $next = \strpos($text, '<', $at + 1);
            $size = ($next === false ? \strlen($text) : $next) - $at;
            if ($size > self::MAX_QUOTES && \substr_count($text, '"', $at, $size) + \substr_count($text, "'", $at, $size) > self::MAX_QUOTES) {
                return true;
            }
        }

        return false;
    }

    /** Whether an element is inside too many others. */
    private static function isDeep(#[\SensitiveParameter] XMLDocument $document): bool
    {
        return new XPath($document)->evaluate('boolean(' . \str_repeat('/*', self::MAX_DEPTH + 1) . ')') === true;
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
     * The child elements with this namespace and name, up to $most: all of them could fill the memory. libxml looks for them,
     * as a walk in PHP is slow. Without a parent there are none.
     *
     * @return list<Element>
     */
    public static function childrenOf(#[\SensitiveParameter] ?Element $parent, string $namespace, string $name, int $most = 2): array
    {
        $document = $parent?->ownerDocument;
        if ($document === null) {
            return [];
        }
        $xpath = new XPath($document);
        $xpath->registerNamespace('n', $namespace);
        $found = $xpath->query("n:{$name}[position() <= {$most}]", $parent);

        return \array_values(\array_filter(\iterator_to_array($found), static fn(mixed $child): bool => $child instanceof Element));
    }

    /** The element at a path of names, or null when a step is absent or comes twice. */
    public static function elementAt(#[\SensitiveParameter] ?Element $start, string $namespace, string ...$path): ?Element
    {
        foreach ($path as $name) {
            $children = self::childrenOf($start, $namespace, $name);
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
