<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\TransportKey;

/**
 * CT-e access key, the 44 characters of a transport document of model 57 (CT-e), 64 (GTV-e) or 67 (CT-e OS)
 * (cteKey.R1 to cteKey.R17). From July 2026 the root and branch of the issuer CNPJ may have letters.
 */
final class CteKey
{
    private const MODELS = ['57' => '134578', '64' => '1278', '67' => '1578'];

    /**
     * Whether the value is a CT-e access key: the layout (cteKey.R1 to R4), the model (R5) and the check digit (R6) are right.
     */
    public static function isValid(string $value): bool
    {
        return self::key()->isValid($value);
    }

    /**
     * The key in groups of four, `dddd dddd ... dddd`. The check digit is not checked (cteKey.R9).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (cteKey.R1, R2, R4, R5)
     */
    public static function format(string $value): string
    {
        return self::key()->format($value);
    }

    /**
     * The 44-character canonical form. The check digit is not checked (cteKey.R10).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (cteKey.R1, R2, R4, R5)
     */
    public static function parse(string $value): string
    {
        return self::key()->parse($value);
    }

    /**
     * The fields of a valid CT-e access key (cteKey.R6, R7).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (cteKey.R1, R2, R4, R5)
     * @throws BrasilInterfaceException invalid_check_digit when the check digit does not match (cteKey.R6)
     */
    public static function getInfo(string $value): CteKeyInfo
    {
        return new CteKeyInfo(...self::key()->getInfo($value));
    }

    /**
     * Builds a CT-e access key from its fields and computes the check digit (cteKey.R11).
     *
     * @throws BrasilInterfaceException invalid_argument naming the first field that is wrong (cteKey.R5, R12 to R17)
     */
    public static function build(CteKeyInput $fields): string
    {
        return self::key()->build([
            'uf' => $fields->uf,
            'yearMonth' => $fields->yearMonth,
            'issuer' => $fields->issuer,
            'model' => $fields->model,
            'series' => $fields->series,
            'number' => $fields->number,
            'emissionType' => $fields->emissionType,
            'numericCode' => $fields->numericCode,
        ]);
    }

    private static function key(): TransportKey
    {
        return new TransportKey('cteKey', self::MODELS, 2009);
    }
}
