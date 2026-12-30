<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Finds and masks the CPFs and CNPJs of a text (documentScan.R1 to R10). */
final class DocumentScan
{
    private const MAX_CODE_POINTS = 1_000_000; // documentScan.R1
    // R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or digit next to it.
    private const CANDIDATE = '#(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])#';
    private const CNPJ_MASK = '**.***.***/****-**'; // R9: no source gives a CNPJ mask, so nothing shows (DEC-403)

    /**
     * The CPFs and CNPJs of a text, in text order. A document written in another form, such as with spaces, is not found,
     * and about 1 in 100 other 11-digit numbers passes as a CPF.
     *
     * @return list<DocumentMatch>
     * @throws BrasilInterfaceException invalid_input for a text that is not UTF-8 or is over 1,000,000 code points (documentScan.R1)
     */
    public static function find(string $text): array
    {
        $found = [];
        $codePoints = 0; // the code points before byte $at
        $at = 0;
        foreach (self::scan('documentScan.find', $text) as ['type' => $type, 'value' => $value, 'from' => $from, 'to' => $to]) {
            $start = $codePoints + \mb_strlen(\substr($text, $at, $from - $at), 'UTF-8');
            $codePoints = $start + ($to - $from); // a candidate is ASCII, so a byte is a code point
            $at = $to;
            $found[] = new DocumentMatch($type, $value, $start, $codePoints);
        }

        return $found;
    }

    /**
     * The text with each valid CPF as `***.ddd.ddd-**` and each valid CNPJ as the R9 mask. The rest does not change.
     * Throws as {@link find} does.
     *
     * @throws BrasilInterfaceException invalid_input for a text that is not UTF-8 or is over 1,000,000 code points (documentScan.R1)
     */
    public static function mask(string $text): string
    {
        $out = '';
        $at = 0;
        foreach (self::scan('documentScan.mask', $text) as ['type' => $type, 'value' => $value, 'from' => $from, 'to' => $to]) {
            $out .= \substr($text, $at, $from - $at) . ($type === 'cpf' ? Cpf::format($value, obfuscate: true) : self::CNPJ_MASK);
            $at = $to;
        }

        return $out . \substr($text, $at);
    }

    /**
     * The valid matches, left to right, with byte offsets (R5, R6). Each candidate is checked once: a refused one moves
     * the search on from its start + 1, and a match from its end, so the search stays linear.
     *
     * @return list<array{type: string, value: string, from: int, to: int}>
     */
    private static function scan(string $fn, string $text): array
    {
        if (\preg_match('//u', $text) !== 1 || \mb_strlen($text, 'UTF-8') > self::MAX_CODE_POINTS) {
            throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: text is not UTF-8 or is over 1,000,000 code points", rule: 'documentScan.R1');
        }

        $found = [];
        $at = 0;
        while (($m = self::next($text, $at)) !== null) {
            [$candidate, $from] = $m[0];
            $cnpj = isset($m[1]);
            $value = $cnpj ? Cnpj::parse($candidate) : Cpf::parse($candidate);
            $valid = $cnpj ? Cnpj::isValid($value) : Cpf::isValid($value);
            $to = $from + \strlen($candidate);
            if ($valid && \ltrim($value, '0') !== '') {
                $found[] = ['type' => $cnpj ? 'cnpj' : 'cpf', 'value' => $value, 'from' => $from, 'to' => $to];
                $at = $to;
            } else {
                $at = $from + 1;
            }
        }

        return $found;
    }

    /**
     * The next candidate at or after a byte offset, with its offset, or null when there is none. A PCRE limit is not an
     * empty answer: it raises a LogicException.
     *
     * @return ?array<int, array{string, int}>
     */
    private static function next(string $text, int $at): ?array
    {
        $m = [];
        $ok = \preg_match(self::CANDIDATE, $text, $m, \PREG_OFFSET_CAPTURE, $at);

        return match ($ok) {
            1 => $m,
            0 => null,
            default => throw new \LogicException('documentScan: PCRE failed (limit reached)'),
        };
    }
}
