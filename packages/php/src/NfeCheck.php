<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Normalise;

/**
 * Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4).
 *
 * Text arguments are `string`: under `strict_types`, a value that is not a string raises `\TypeError` before the function runs (C-NORM-1).
 */
final class NfeCheck
{
    private const DECIMAL_PATTERN = '/\A([0-9]+)(?:\.([0-9]+))?\z/';
    private const HALF_ITEM_SCALE = '500000000000'; // 10^12 / 2
    /**
     * Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2).
     *
     * Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
     * NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
     *
     * @throws BrasilInterfaceException invalid_input when any monetary amount is not a non-negative integer
     */
    public static function expectedTotal(
        mixed $productsTotalCents,
        mixed $discountCents,
        mixed $icmsDesonCents,
        mixed $additionsCents,
    ): int {
        if (
            !self::isNonNegativeInt($productsTotalCents)
            || !self::isNonNegativeInt($discountCents)
            || !self::isNonNegativeInt($icmsDesonCents)
            || !self::isNonNegativeInt($additionsCents)
        ) {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'nfeCheck.expectedTotal',
                'nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents',
                rule: 'nfeCheck.R1',
            );
        }

        return $productsTotalCents - $discountCents - $icmsDesonCents + $additionsCents;
    }

    /**
     * Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (nfeCheck.R3).
     *
     * Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
     * NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
     *
     * @return list<string>
     */
    public static function check(NfeCheckInput $fields): array
    {
        $issues = [];
        $keyValid = NfeKey::isValid($fields->accessKey);
        if (!$keyValid) {
            $issues[] = 'invalid_access_key';
        }
        $issuerValid = Cnpj::isValid($fields->issuerCnpj);
        if (!$issuerValid) {
            $issues[] = 'invalid_issuer_cnpj';
        }
        if ($keyValid && $issuerValid) {
            $keyIssuer = NfeKey::getInfo($fields->accessKey)->issuer;
            $canonicalIssuer = Cnpj::parse($fields->issuerCnpj);
            if ($keyIssuer !== $canonicalIssuer) {
                $issues[] = 'issuer_key_mismatch';
            }
        }
        // Text that is not valid UTF-8 is not empty: it is a document that no check accepts.
        if (\preg_match('//u', $fields->recipientDocument) !== 1 || Normalise::trim($fields->recipientDocument) !== '') {
            if (!Cpf::isValid($fields->recipientDocument) && !Cnpj::isValid($fields->recipientDocument)) {
                $issues[] = 'invalid_recipient_document';
            }
        }
        if (
            $fields->productsTotalCents < 0
            || $fields->discountCents < 0
            || $fields->icmsDesonCents < 0
            || $fields->additionsCents < 0
            || $fields->invoiceTotalCents < 0
        ) {
            $issues[] = 'negative_amount';
        } else {
            $expected = $fields->productsTotalCents
                - $fields->discountCents
                - $fields->icmsDesonCents
                + $fields->additionsCents;
            if ($fields->invoiceTotalCents !== $expected) {
                $issues[] = 'total_mismatch';
            }
        }

        return $issues;
    }

    /**
     * Checks NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom` vs `vProd` with R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (nfeCheck.R4).
     *
     * @return list<string>
     */
    public static function checkItem(NfeCheckItemInput $fields): array
    {
        $issues = [];
        if (!Ncm::isValid($fields->ncmCode)) {
            $issues[] = 'invalid_ncm';
        }
        if (!Cfop::isValid($fields->cfopCode)) {
            $issues[] = 'invalid_cfop';
        }
        if (!Cst::isValid($fields->taxSituation) && !Csosn::isValid($fields->taxSituation)) {
            $issues[] = 'invalid_tax_situation';
        }
        $qScaled = self::parseDecimalScaled($fields->quantity, 11, 4);
        $uScaled = self::parseDecimalScaled($fields->unitPrice, 11, 10);
        if ($qScaled === null || $uScaled === null || $fields->itemTotalCents < 0) {
            $issues[] = 'invalid_amount';
        } else {
            $expectedCents = self::roundHalfEvenScale12(self::mulDecimal($qScaled, $uScaled));
            if (!self::decimalWithinOne($expectedCents, (string) $fields->itemTotalCents)) {
                $issues[] = 'item_total_mismatch';
            }
        }

        return $issues;
    }

    private static function parseDecimalScaled(string $value, int $maxInt, int $maxFrac): ?string
    {
        $s = Normalise::trimmed($value);
        if (\preg_match(self::DECIMAL_PATTERN, $s, $match) !== 1) {
            return null;
        }
        $intPart = $match[1];
        $fracPart = $match[2] ?? '';
        if (\strlen($intPart) > $maxInt || \strlen($fracPart) > $maxFrac) {
            return null;
        }

        return $intPart . \str_pad($fracPart, $maxFrac, '0');
    }

    private static function mulDecimal(string $a, string $b): string
    {
        $lenA = \strlen($a);
        $lenB = \strlen($b);
        $res = \array_fill(0, $lenA + $lenB, 0);
        for ($i = $lenA - 1; $i >= 0; --$i) {
            $da = \ord($a[$i]) - 48;
            if ($da === 0) {
                continue;
            }
            for ($j = $lenB - 1; $j >= 0; --$j) {
                $res[$i + $j + 1] += $da * (\ord($b[$j]) - 48);
            }
        }
        for ($k = $lenA + $lenB - 1; $k > 0; --$k) {
            $carry = \intdiv($res[$k], 10);
            $res[$k] %= 10;
            $res[$k - 1] += $carry;
        }
        $out = \ltrim(\implode('', $res), '0');

        return $out === '' ? '0' : $out;
    }

    private static function roundHalfEvenScale12(string $product): string
    {
        $len = \strlen($product);
        if ($len < 12) {
            return '0';
        }
        $qStr = $len === 12 ? '0' : \substr($product, 0, -12);
        $rem = $len === 12 ? $product : \substr($product, -12);
        $cmp = \strcmp($rem, self::HALF_ITEM_SCALE);
        $lastDigit = \ord($qStr[\strlen($qStr) - 1]) - 48;
        if ($cmp > 0 || ($cmp === 0 && ($lastDigit % 2) !== 0)) {
            return self::addOneDecimal($qStr);
        }

        return $qStr;
    }

    private static function addOneDecimal(string $value): string
    {
        $chars = $value;
        for ($i = \strlen($chars) - 1; $i >= 0; --$i) {
            if ($chars[$i] !== '9') {
                $chars[$i] = \chr(\ord($chars[$i]) + 1);

                return $chars;
            }
            $chars[$i] = '0';
        }

        return '1' . $chars;
    }

    private static function decimalWithinOne(string $a, string $b): bool
    {
        if ($a === $b) {
            return true;
        }

        return self::addOneDecimal($a) === $b || self::addOneDecimal($b) === $a;
    }

    /** @phpstan-assert-if-true int<0, max> $value */
    private static function isNonNegativeInt(mixed $value): bool
    {
        return \is_int($value) && $value >= 0;
    }
}
