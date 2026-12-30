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
     * @return list<string>
     */
    public static function check(
        string $accessKey,
        string $issuerCnpj,
        string $recipientDocument,
        mixed $productsTotalCents,
        mixed $discountCents,
        mixed $icmsDesonCents,
        mixed $additionsCents,
        mixed $invoiceTotalCents,
    ): array {
        $issues = [];
        $keyValid = NfeKey::isValid($accessKey);
        if (!$keyValid) {
            $issues[] = 'invalid_access_key';
        }
        $issuerValid = Cnpj::isValid($issuerCnpj);
        if (!$issuerValid) {
            $issues[] = 'invalid_issuer_cnpj';
        }
        if ($keyValid && $issuerValid) {
            $keyIssuer = NfeKey::getInfo($accessKey)->issuer;
            $canonicalIssuer = Cnpj::parse($issuerCnpj);
            if ($keyIssuer !== $canonicalIssuer) {
                $issues[] = 'issuer_key_mismatch';
            }
        }
        if (\trim($recipientDocument) !== '') {
            if (!Cpf::isValid($recipientDocument) && !Cnpj::isValid($recipientDocument)) {
                $issues[] = 'invalid_recipient_document';
            }
        }
        if (
            !self::isNonNegativeInt($productsTotalCents)
            || !self::isNonNegativeInt($discountCents)
            || !self::isNonNegativeInt($icmsDesonCents)
            || !self::isNonNegativeInt($additionsCents)
            || !self::isNonNegativeInt($invoiceTotalCents)
        ) {
            $issues[] = 'negative_amount';
        } else {
            $expected = $productsTotalCents - $discountCents - $icmsDesonCents + $additionsCents;
            if ($invoiceTotalCents !== $expected) {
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
    public static function checkItem(
        string $ncmCode,
        string $cfopCode,
        string $taxSituation,
        string $quantity,
        string $unitPrice,
        mixed $itemTotalCents,
    ): array {
        $issues = [];
        if (!Ncm::isValid($ncmCode)) {
            $issues[] = 'invalid_ncm';
        }
        if (!Cfop::isValid($cfopCode)) {
            $issues[] = 'invalid_cfop';
        }
        if (!Cst::isValid($taxSituation) && !Csosn::isValid($taxSituation)) {
            $issues[] = 'invalid_tax_situation';
        }
        $qScaled = self::parseDecimalScaled($quantity, 11, 4);
        $uScaled = self::parseDecimalScaled($unitPrice, 11, 10);
        if ($qScaled === null || $uScaled === null || !self::isNonNegativeInt($itemTotalCents)) {
            $issues[] = 'negative_amount';
        } else {
            $expectedCents = self::roundHalfEvenScale12(self::mulDecimal($qScaled, $uScaled));
            if (!self::decimalWithinOne($expectedCents, (string) $itemTotalCents)) {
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
