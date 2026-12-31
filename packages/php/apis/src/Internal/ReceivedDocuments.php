<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

use BrasilInterface\Apis\ReceivedDocument;
use BrasilInterface\Apis\ReceivedEventSummary;
use BrasilInterface\Apis\ReceivedInvoiceSummary;
use Dom\Element;

/** The documents of a reply of ReceivedInvoice (receivedInvoice.R5, R8, R9). */
final class ReceivedDocuments
{
    /** The namespace of the reply and of every document. */
    public const NFE = 'http://www.portalfiscal.inf.br/nfe';
    /** After gzip (receivedInvoice.R4). */
    private const MAX_DOCUMENT = Http::MEBIBYTE;
    /** The `<` of a document (receivedInvoice.R5). */
    private const MAX_TAGS = 150000;
    /** The bytes given to zlib at a time: they can become a thousand times as many. */
    private const CHUNK = 4096;
    private const KEY = '/\A[0-9]{6}[0-9A-Z]{12}[0-9]{26}\z/';
    private const KEY_ID = 'NFe';
    /** The cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3. */
    private const PROTOCOL_STATUS = [
        '100' => 'authorized', '150' => 'authorized',
        '101' => 'cancelled', '151' => 'cancelled',
        '110' => 'denied', '301' => 'denied', '302' => 'denied', '303' => 'denied',
    ];
    /** The cSitNFe of a summary: NT 2014.002, 3.11.1. */
    private const SUMMARY_STATUS = ['1' => 'authorized', '2' => 'denied', '3' => 'cancelled'];

    /** The document of a docZip. One that cannot be read is `unreadable`, with no error. */
    public static function documentOf(#[\SensitiveParameter] Element $zipped): ReceivedDocument
    {
        $nsu = $zipped->getAttribute('NSU');
        $schema = $zipped->getAttribute('schema');
        $xml = self::unzipped((string) Xml::textOf($zipped));
        $root = $xml === null ? null : Xml::rootOf($xml, self::MAX_TAGS);
        if ($root === null) {
            return new ReceivedDocument($nsu, $schema, 'unreadable', $xml);
        }

        return match ($root->namespaceURI === self::NFE ? $root->localName : null) {
            'nfeProc' => self::invoice($nsu, $schema, $xml, $root),
            'resNFe' => new ReceivedDocument(
                $nsu,
                $schema,
                'invoiceSummary',
                $xml,
                self::keyOf(self::textAt($root, 'chNFe')),
                self::invoiceOf(self::SUMMARY_STATUS[self::textAt($root, 'cSitNFe') ?? ''] ?? null, [
                    self::taxIdAt($root),
                    self::textAt($root, 'xNome'),
                    self::textAt($root, 'dhEmi'),
                    self::textAt($root, 'vNF'),
                ]),
            ),
            'procEventoNFe' => self::event($nsu, $schema, $xml, $root),
            'resEvento' => new ReceivedDocument($nsu, $schema, 'eventSummary', $xml, self::keyOf(self::textAt($root, 'chNFe')), event: self::eventOf([
                self::textAt($root, 'tpEvento'),
                self::textAt($root, 'nSeqEvento'),
                self::textAt($root, 'xEvento'),
                self::textAt($root, 'dhEvento'),
                self::textAt($root, 'nProt'),
            ])),
            default => new ReceivedDocument($nsu, $schema, 'other', $xml),
        };
    }

    /** The text at a path of NF-e elements, or null when it is absent, empty or comes twice. */
    public static function textAt(#[\SensitiveParameter] ?Element $start, string ...$path): ?string
    {
        $element = Xml::elementAt($start, self::NFE, ...$path);
        $text = $element === null ? null : Xml::textOf($element);

        return $text === '' ? null : $text;
    }

    private static function invoice(?string $nsu, ?string $schema, string $xml, Element $root): ReceivedDocument
    {
        $info = Xml::elementAt($root, self::NFE, 'NFe', 'infNFe');
        $issuer = Xml::elementAt($info, self::NFE, 'emit');
        $id = (string) $info?->getAttribute('Id');

        return new ReceivedDocument(
            $nsu,
            $schema,
            'invoice',
            $xml,
            self::keyOf(\str_starts_with($id, self::KEY_ID) ? \substr($id, \strlen(self::KEY_ID)) : null),
            self::invoiceOf(self::PROTOCOL_STATUS[self::textAt($root, 'protNFe', 'infProt', 'cStat') ?? ''] ?? null, [
                self::taxIdAt($issuer),
                self::textAt($issuer, 'xNome'),
                self::textAt($info, 'ide', 'dhEmi'),
                self::textAt($info, 'total', 'ICMSTot', 'vNF'),
            ]),
        );
    }

    private static function event(?string $nsu, ?string $schema, string $xml, Element $root): ReceivedDocument
    {
        $info = Xml::elementAt($root, self::NFE, 'evento', 'infEvento');

        return new ReceivedDocument($nsu, $schema, 'event', $xml, self::keyOf(self::textAt($info, 'chNFe')), event: self::eventOf([
            self::textAt($info, 'tpEvento'),
            self::textAt($info, 'nSeqEvento'),
            self::textAt($info, 'detEvento', 'descEvento'),
            self::textAt($info, 'dhEvento'),
            // The protocol of the event itself: detEvento may have the one of the invoice.
            self::textAt($root, 'retEvento', 'infEvento', 'nProt'),
        ]));
    }

    /**
     * The fields of an invoice, or null when one has no value (receivedInvoice.R9).
     *
     * @param 'authorized'|'denied'|'cancelled'|null         $status
     * @param array{?string, ?string, ?string, ?string} $fields
     */
    private static function invoiceOf(?string $status, array $fields): ?ReceivedInvoiceSummary
    {
        return \in_array(null, $fields, true) ? null : new ReceivedInvoiceSummary(...[...$fields, $status]);
    }

    /**
     * The fields of an event, or null when one has no value (receivedInvoice.R9).
     *
     * @param array{?string, ?string, ?string, ?string, ?string} $fields
     */
    private static function eventOf(array $fields): ?ReceivedEventSummary
    {
        return \in_array(null, $fields, true) ? null : new ReceivedEventSummary(...$fields);
    }

    /** The CNPJ or the CPF. A layout has one of them, so both is a field that comes twice. */
    private static function taxIdAt(?Element $start): ?string
    {
        $found = [...Xml::childrenOf($start, self::NFE, 'CNPJ'), ...Xml::childrenOf($start, self::NFE, 'CPF')];
        $text = \count($found) === 1 ? Xml::textOf($found[0]) : null;

        return $text === '' ? null : $text;
    }

    /** A key, or null for a text of another shape (receivedInvoice.R8). */
    private static function keyOf(?string $text): ?string
    {
        return $text !== null && \preg_match(self::KEY, $text) === 1 ? $text : null;
    }

    /** The text of a docZip, or null for bad base64, gzip or UTF-8, or one too long. */
    private static function unzipped(string $content): ?string
    {
        $base64 = \str_replace([' ', "\t", "\r", "\n"], '', $content);
        // PHP itself refuses other characters and wrong padding, but takes a text with no padding.
        $text = \strlen($base64) % 4 === 0 ? self::gunzipped((string) \base64_decode($base64, true)) : null;

        return Text::wellFormed($text) ? $text : null;
    }

    /**
     * The text of a gzip of one or more members, or null for a bad one. It stops at the limit, before a gzip bomb fills the
     * memory. gzdecode() is not used: it gives the first member alone, and skips what follows it.
     */
    private static function gunzipped(string $packed): ?string
    {
        $text = '';
        $member = \inflate_init(\ZLIB_ENCODING_GZIP);
        $start = 0;
        do {
            $at = $start;
            do {
                $chunk = \substr($packed, $at, self::CHUNK);
                // After the end of a member, zlib in PHP begins the next one by itself.
                $part = $chunk === '' || $member === false ? false : @\inflate_add($member, $chunk);
                if ($part === false || \strlen($text) + \strlen($part) > self::MAX_DOCUMENT) {
                    return null;
                }
                $text .= $part;
                $at += self::CHUNK;
            } while (\inflate_get_status($member) !== \ZLIB_STREAM_END);
            $start += \inflate_get_read_len($member);
        } while ($start < \strlen($packed));

        return $text;
    }
}
