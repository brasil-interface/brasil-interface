<?php

declare(strict_types=1);

namespace BrasilInterface\Internal;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\Cnpj;
use BrasilInterface\Cpf;

/**
 * The rules every Pix body shares: a field as a JSON string, an amount in hundredths, a code and the payer's document (pixCharge.R2,
 * R3, R5, R6). Internal: the Pix functions use it, nothing else does.
 */
final class PixFields
{
    private const MONEY = '/\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z/'; // pixCharge.R5
    private const CONTROL = '/\p{Cc}/u'; // pixCharge.R2

    /** The invalid_argument error of a field that breaks `$rule`. */
    public static function bad(string $fn, string $field, string $rule): BrasilInterfaceException
    {
        return BrasilInterfaceException::badArgument($fn, $field, $rule, "bad {$field}");
    }

    /**
     * Refuses the first field, in order, that is not valid UTF-8: such a field is not text (C-NORM-1), so it breaks `$rule`, the rule of
     * a field that is not text, and never reaches the output. A null field is absent.
     *
     * @param array<string, ?string> $fields
     */
    public static function utf8(string $fn, string $rule, array $fields): void
    {
        foreach ($fields as $field => $text) {
            if ($text !== null && !\mb_check_encoding($text, 'UTF-8')) {
                throw self::bad($fn, $field, $rule);
            }
        }
    }

    /** Text as a JSON string. It has no control character, so only `"` and `\` take a backslash (pixCharge.R3). */
    public static function quote(string $text): string
    {
        return '"' . \strtr($text, ['\\' => '\\\\', '"' => '\\"']) . '"';
    }

    /** Hundredths with two places, in quotes (pixCharge.R5). */
    public static function money(int $hundredths): string
    {
        return \sprintf('"%d.%02d"', \intdiv($hundredths, 100), $hundredths % 100);
    }

    /** An amount above zero, in hundredths, from its text (pixCharge.R5). */
    public static function hundredths(string $fn, string $field, string $rule, string $text): int
    {
        if (\preg_match(self::MONEY, $text, $m) !== 1) {
            throw self::bad($fn, $field, $rule);
        }
        $value = (int) ($m[1] . \str_pad($m[2] ?? '', 2, '0'));
        if ($value === 0) {
            throw self::bad($fn, $field, $rule);
        }

        return $value;
    }

    /**
     * The text as a JSON string, when it has from 1 to `$max` code points and no control character (pixCharge.R2). A control character
     * breaks `$control`, or `$rule` when it is null. The builder has checked that the text is UTF-8 with {@see utf8} first.
     */
    public static function text(string $fn, string $field, string $rule, int $max, string $text, ?string $control = null): string
    {
        $length = \mb_strlen($text, 'UTF-8');
        if ($length < 1 || $length > $max) {
            throw self::bad($fn, $field, $rule);
        }
        if (\preg_match(self::CONTROL, $text) === 1) {
            throw self::bad($fn, $field, $control ?? $rule);
        }

        return self::quote($text);
    }

    /** The `cpf` or `cnpj` member of the payer, masked or not, without the mask (pixCharge.R6). */
    public static function document(string $fn, string $id, string $rule): string
    {
        if (Cpf::isValid($id)) {
            return '"cpf":"' . Cpf::parse($id) . '"';
        }
        if (Cnpj::isValid($id)) {
            return '"cnpj":"' . Cnpj::parse($id) . '"';
        }

        throw self::bad($fn, 'payerTaxId', $rule);
    }

    /**
     * The text when it is one of `$codes`, as it came, or invalid_argument (`$rule`).
     *
     * @param list<string> $codes
     */
    public static function choice(string $fn, string $field, string $rule, array $codes, string $text): string
    {
        if (!\in_array($text, $codes, true)) {
            throw self::bad($fn, $field, $rule);
        }

        return $text;
    }
}
