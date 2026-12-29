<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\TransportKey;

/**
 * MDF-e access key, the 44 characters of a transport document of model 58 (mdfeKey.R1 to mdfeKey.R18). From July 2026
 * the root and branch of the issuer CNPJ may have letters.
 */
final class MdfeKey
{
    /**
     * Whether the value is an MDF-e access key: the layout (mdfeKey.R1 to R4), the model (R5) and the check digit (R6) are right.
     */
    public static function isValid(string $value): bool
    {
        return self::key()->isValid($value);
    }

    /**
     * The key in groups of four, `dddd dddd ... dddd`. The check digit is not checked (mdfeKey.R9).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (mdfeKey.R1, R2, R4, R5)
     */
    public static function format(string $value): string
    {
        return self::key()->format($value);
    }

    /**
     * The 44-character canonical form. The check digit is not checked (mdfeKey.R10).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (mdfeKey.R1, R2, R4, R5)
     */
    public static function parse(string $value): string
    {
        return self::key()->parse($value);
    }

    /**
     * The fields of a valid MDF-e access key (mdfeKey.R6, R7).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (mdfeKey.R1, R2, R4, R5)
     * @throws BrasilInterfaceException invalid_check_digit when the check digit does not match (mdfeKey.R6)
     */
    public static function getInfo(string $value): MdfeKeyInfo
    {
        return new MdfeKeyInfo(...self::key()->getInfo($value));
    }

    /**
     * Builds an MDF-e access key from its fields and computes the check digit (mdfeKey.R11).
     *
     * @throws BrasilInterfaceException invalid_argument naming the first field that is wrong (mdfeKey.R12 to R18)
     */
    public static function build(MdfeKeyInput $fields): string
    {
        $key = self::key()->build([
            'uf' => $fields->uf,
            'yearMonth' => $fields->yearMonth,
            'issuer' => $fields->issuer,
            'model' => '58',
            'series' => $fields->series,
            'number' => $fields->number,
            'emissionType' => $fields->emissionType,
            'numericCode' => $fields->numericCode,
        ]);
        if (!self::seriesFits(Cnpj::isValid($fields->issuer), $key)) {
            throw BrasilInterfaceException::badArgument('mdfeKey.build', 'series', 'mdfeKey.R18', 'the series does not fit the issuer');
        }

        return $key;
    }

    /** Whether the series is one of a company, or of a person: 920 to 969, or any in the emission type 3 (mdfeKey.R18). */
    private static function seriesFits(bool $company, string $key): bool
    {
        $reserved = \preg_match('/\A9[2-6]/', \substr($key, 22, 3)) === 1;

        return $company ? !$reserved : $reserved || $key[34] === '3';
    }

    private static function key(): TransportKey
    {
        return new TransportKey('mdfeKey', ['58' => '123'], 2012);
    }
}
