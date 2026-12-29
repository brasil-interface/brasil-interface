<?php

declare(strict_types=1);

namespace BrasilInterface\Internal;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\Cnpj;
use BrasilInterface\Cpf;
use BrasilInterface\ErrorKind;

/**
 * The access key of a transport document, CT-e (cteKey) and MDF-e (mdfeKey): the NF-e layout with a model of its own.
 * The rules are numbered R1 to R17 under `$domain`, and the public classes are thin wrappers over this one.
 */
final readonly class TransportKey
{
    private const SEPARATORS = ' ';
    private const LAYOUT = '/\A[0-9]{6}[A-Z0-9]{12}[0-9]{26}\z/';
    private const MASK = 'dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd';
    // The 27 IBGE codes of the UFs (R12).
    private const UF = '/\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z/';
    private const YEAR_MONTH = '/\A20[0-9]{2}-(?:0[1-9]|1[0-2])\z/';
    private const PADDED_CPF = '/\A000[0-9]{11}\z/';
    private const ZEROS = '/\A0+\z/';
    private const SERIES = '/\A[0-9]{1,3}\z/';
    private const NUMBER = '/\A(?!0+\z)[0-9]{1,9}\z/';
    private const NUMERIC_CODE = '/\A[0-9]{8}\z/';
    /** The fields of build in the order of the key, which is the order they are checked in (R11). */
    private const ORDER = ['uf', 'yearMonth', 'issuer', 'model', 'series', 'number', 'emissionType', 'numericCode'];
    /** The rule each field breaks when it is wrong (R5, R12 to R17). */
    private const RULE = [
        'uf' => 'R12', 'yearMonth' => 'R13', 'issuer' => 'R14', 'model' => 'R5',
        'series' => 'R15', 'number' => 'R15', 'emissionType' => 'R16', 'numericCode' => 'R17',
    ];

    /**
     * @param array<int|string, string> $models the emission types each model allows (R5, R16)
     * @param int                   $firstYear the first year of the document (R13)
     */
    public function __construct(
        private string $domain,
        private array $models,
        private int $firstYear,
    ) {}

    /** Whether the value is a key with the layout (R1 to R5) and the check digit (R6) right. */
    public function isValid(string $value): bool
    {
        $s = Normalise::canonical($value, self::SEPARATORS, self::LAYOUT, upper: true);

        return $s !== null && $this->hasModel($s) && self::checkDigitOk($s);
    }

    /**
     * The key in groups of four, `dddd dddd ... dddd`. The check digit is not checked (R9).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (R1, R2, R4, R5)
     */
    public function format(string $value): string
    {
        return Digits::mask(self::MASK, $this->canonical("{$this->domain}.format", $value));
    }

    /**
     * The 44-character canonical form. The check digit is not checked (R10).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (R1, R2, R4, R5)
     */
    public function parse(string $value): string
    {
        return $this->canonical("{$this->domain}.parse", $value);
    }

    /**
     * The fields of a valid key (R6, R7, R8).
     *
     * @return array<string, string>
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape (R1, R2, R4, R5)
     * @throws BrasilInterfaceException invalid_check_digit when the check digit does not match (R6)
     */
    public function getInfo(string $value): array
    {
        $fn = "{$this->domain}.getInfo";
        $s = $this->canonical($fn, $value);
        if (!self::checkDigitOk($s)) {
            throw new BrasilInterfaceException(ErrorKind::InvalidCheckDigit, $fn, "{$fn}: check digit does not match", rule: "{$this->domain}.R6");
        }

        return [
            'uf' => \substr($s, 0, 2),
            'yearMonth' => '20' . \substr($s, 2, 2) . '-' . \substr($s, 4, 2),
            'issuer' => \substr($s, 6, 14),
            'model' => \substr($s, 20, 2),
            'series' => \substr($s, 22, 3),
            'number' => \substr($s, 25, 9),
            'emissionType' => $s[34],
            'numericCode' => \substr($s, 35, 8),
            'checkDigit' => $s[43],
        ];
    }

    /**
     * The key of the fields, with its check digit (R11). The first field that is wrong raises invalid_argument with
     * its rule. The caller checks that each field is present and is text.
     *
     * @param array<string, string> $fields
     * @throws BrasilInterfaceException invalid_argument naming the first field that is wrong (R5, R12 to R17)
     */
    public function build(array $fields): string
    {
        $fn = "{$this->domain}.build";
        $body = '';
        foreach (self::ORDER as $name) {
            $text = $this->read($name, $fields[$name], $fields['model']);
            if ($text === null) {
                throw BrasilInterfaceException::badArgument($fn, $name, $this->domain . '.' . self::RULE[$name], "bad {$name}");
            }
            $body .= $text;
        }

        return $body . Digits::keyCheckDigit($body);
    }

    /** The canonical key, or invalid_input naming the first rule the value breaks: the layout (R1, R2, R4), then the model (R5). */
    private function canonical(string $fn, string $value): string
    {
        $d = $this->domain;
        $s = Normalise::canonicalOrThrow($fn, $value, self::SEPARATORS, self::LAYOUT, "{$d}.R4", upper: true, steps: new Steps("{$d}.R2", "{$d}.R1", "{$d}.R1", size: 44, chars: 'A-Z0-9'));
        if (!$this->hasModel($s)) {
            throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: model is not one of the models of {$d}", rule: "{$d}.R5");
        }

        return $s;
    }

    /** Whether positions 21-22 are a model of the domain (R5). */
    private function hasModel(string $s): bool
    {
        return isset($this->models[\substr($s, 20, 2)]);
    }

    /** The text a field of build gives to the key, or null when the field breaks its rule. `$model` is the model field. */
    private function read(string $name, string $value, string $model): ?string
    {
        return match ($name) {
            'uf' => \preg_match(self::UF, $value) === 1 ? $value : null,
            'yearMonth' => \preg_match(self::YEAR_MONTH, $value) === 1 && (int) \substr($value, 0, 4) >= $this->firstYear
                ? \substr($value, 2, 2) . \substr($value, 5)
                : null,
            'issuer' => self::issuer($value),
            'model' => isset($this->models[$value]) ? $value : null,
            'series' => \preg_match(self::SERIES, $value) === 1 ? \str_pad($value, 3, '0', \STR_PAD_LEFT) : null,
            'number' => \preg_match(self::NUMBER, $value) === 1 ? \str_pad($value, 9, '0', \STR_PAD_LEFT) : null,
            'emissionType' => \strlen($value) === 1 && \str_contains($this->models[$model], $value) ? $value : null,
            default => \preg_match(self::NUMERIC_CODE, $value) === 1 ? $value : null, // numericCode, the last of ORDER
        };
    }

    /** The 14 characters of an issuer: a CNPJ that is not all zeros, or a CPF after three zeros. Null for neither (R14). */
    private static function issuer(string $value): ?string
    {
        if (Cnpj::isValid($value)) {
            $company = Cnpj::parse($value);

            return \preg_match(self::ZEROS, $company) === 1 ? null : $company;
        }
        $person = \preg_match(self::PADDED_CPF, $value) === 1 ? \substr($value, 3) : $value;

        return Cpf::isValid($person) ? '000' . Cpf::parse($person) : null;
    }

    /** The check digit (position 44) is the key check digit of the first 43 characters (R6). */
    private static function checkDigitOk(string $s): bool
    {
        return Digits::keyCheckDigit(\substr($s, 0, 43)) === Digits::value($s, 43);
    }
}
