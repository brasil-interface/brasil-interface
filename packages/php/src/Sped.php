<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Normalise;

/** Offline pre-submission structural checker for unsigned pipe-delimited SPED EFD-ICMS/IPI text files (before digital signing). */
final class Sped
{
    private const REG_RE = '/\A[0-9A-Z]{4}\z/u';
    private const DATE8_RE = '/\A[0-9]{8}\z/u';

    /**
     * Checks the envelope structure, block closers (x990), register counts (9900), and opening dates (0000)
     * of an unsigned pipe-delimited SPED EFD-ICMS/IPI file.
     *
     * @throws BrasilInterfaceException invalid_input when input is empty or whitespace-only (sped.R1)
     */
    public static function checkStructure(string $value): SpedCheckResult
    {
        if (Normalise::trimmed($value) === '') {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'sped.checkStructure',
                'SPED content must be a non-empty string',
                rule: 'sped.R1',
            );
        }

        $normalized = \str_replace("\r\n", "\n", $value);
        if (\str_ends_with($normalized, "\n")) {
            $normalized = \substr($normalized, 0, -1);
        }
        $lines = \explode("\n", $normalized);
        $lineCount = \count($lines);

        $issues = [];
        /** @var array<array-key, int> $counts */
        $counts = [];
        /** @var array<array-key, int> $blockCounts */
        $blockCounts = [];
        /** @var list<array{lineNo: int, register: string, fields: list<string>}> $parsed */
        $parsed = [];

        foreach ($lines as $i => $raw) {
            $lineNo = $i + 1;
            if (!\str_starts_with($raw, '|') || !\str_ends_with($raw, '|') || \strlen($raw) < 2) {
                $issues[] = new SpedIssue($lineNo, '', 'bad_framing', "line must start and end with '|'");
                continue;
            }
            $fields = \explode('|', \substr($raw, 1, -1));
            $reg = $fields[0];
            if (\preg_match(self::REG_RE, $reg) !== 1) {
                $issues[] = new SpedIssue($lineNo, $reg, 'bad_register', "invalid register code: {$reg}");
                continue;
            }
            $counts[$reg] = ($counts[$reg] ?? 0) + 1;
            $blk = $reg[0];
            $blockCounts[$blk] = ($blockCounts[$blk] ?? 0) + 1;
            $parsed[] = ['lineNo' => $lineNo, 'register' => $reg, 'fields' => $fields];
        }

        $first = $parsed[0] ?? null;
        if ($first === null || $first['lineNo'] !== 1 || $first['register'] !== '0000') {
            $issues[] = new SpedIssue(1, $first['register'] ?? '', 'missing_opening', 'first line must be register 0000');
        }
        $last = $parsed === [] ? null : $parsed[\count($parsed) - 1];
        if ($last === null || $last['lineNo'] !== $lineCount || $last['register'] !== '9999') {
            $issues[] = new SpedIssue($lineCount, $last['register'] ?? '', 'missing_closing', 'last line must be register 9999');
        }

        /** @var array<array-key, true> $seen9900 */
        $seen9900 = [];
        $has9900 = ($counts['9900'] ?? 0) > 0;

        foreach ($parsed as $row) {
            $reg = $row['register'];
            $fields = $row['fields'];
            if ($reg === '0000') {
                $dtIniRaw = $fields[3] ?? '';
                $dtFinRaw = $fields[4] ?? '';
                if (\preg_match(self::DATE8_RE, $dtIniRaw) === 1 && \preg_match(self::DATE8_RE, $dtFinRaw) === 1) {
                    $ini = self::parseDdmmyyyy($dtIniRaw);
                    $fin = self::parseDdmmyyyy($dtFinRaw);
                    if ($ini === null || $fin === null) {
                        $issues[] = new SpedIssue($row['lineNo'], '0000', 'invalid_date_range', 'invalid DT_INI or DT_FIN date');
                    } elseif ($ini > $fin) {
                        $issues[] = new SpedIssue($row['lineNo'], '0000', 'invalid_date_range', 'DT_INI is after DT_FIN');
                    }
                }
            } elseif ($reg === '9900') {
                $target = $fields[1] ?? '';
                $declaredRaw = $fields[2] ?? '';
                if (isset($seen9900[$target])) {
                    $issues[] = new SpedIssue(
                        $row['lineNo'],
                        '9900',
                        'duplicate_register_count',
                        "duplicate 9900 count for register {$target}",
                    );
                } else {
                    $seen9900[$target] = true;
                }
                $actual = $counts[$target] ?? 0;
                if (self::parseCount($declaredRaw) !== $actual) {
                    $issues[] = new SpedIssue(
                        $row['lineNo'],
                        '9900',
                        'register_count_mismatch',
                        "register {$target} count mismatch: declared {$declaredRaw}, actual {$actual}",
                    );
                }
            } elseif (\str_ends_with($reg, '990')) {
                $blk = $reg[0];
                $actual = $blockCounts[$blk] ?? 0;
                $declaredRaw = $fields[1] ?? '';
                if (self::parseCount($declaredRaw) !== $actual) {
                    $code = $reg === '9990' ? 'block9_count_mismatch' : 'block_count_mismatch';
                    $issues[] = new SpedIssue(
                        $row['lineNo'],
                        $reg,
                        $code,
                        "block {$blk} count mismatch: declared {$declaredRaw}, actual {$actual}",
                    );
                }
            } elseif ($reg === '9999') {
                $declaredRaw = $fields[1] ?? '';
                if (self::parseCount($declaredRaw) !== $lineCount) {
                    $issues[] = new SpedIssue(
                        $row['lineNo'],
                        '9999',
                        'line_count_mismatch',
                        "line count mismatch: declared {$declaredRaw}, actual {$lineCount}",
                    );
                }
            }
        }

        if ($has9900) {
            $regs = \array_map(\strval(...), \array_keys($counts));
            \sort($regs, \SORT_STRING);
            foreach ($regs as $reg) {
                if (!isset($seen9900[$reg])) {
                    $issues[] = new SpedIssue(
                        0,
                        $reg,
                        'missing_register_count',
                        "missing 9900 count for register {$reg}",
                    );
                }
            }
        }

        return new SpedCheckResult($issues === [], $lineCount, $issues);
    }

    private static function parseDdmmyyyy(string $s): ?int
    {
        $d = (int) \substr($s, 0, 2);
        $mo = (int) \substr($s, 2, 2);
        $y = (int) \substr($s, 4, 4);
        if (!\checkdate($mo, $d, $y)) {
            return null;
        }

        return $y * 10000 + $mo * 100 + $d;
    }

    private static function parseCount(string $raw): int
    {
        return \ctype_digit($raw) ? (int) $raw : -1;
    }
}
