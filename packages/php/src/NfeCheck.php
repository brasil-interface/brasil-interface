<?php

declare(strict_types=1);

namespace BrasilInterface;

/**
 * Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4).
 *
 * Text arguments are `string`: under `strict_types`, a value that is not a string raises `\TypeError` before the function runs (C-NORM-1).
 */
final class NfeCheck
{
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
     * Checks NCM, CFOP, CST/CSOSN, and item total (`quantity * unitPriceCents == itemTotalCents`) of one NF-e item (nfeCheck.R4).
     *
     * @return list<string>
     */
    public static function checkItem(
        string $ncmCode,
        string $cfopCode,
        string $taxSituation,
        mixed $quantity,
        mixed $unitPriceCents,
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
        if (
            !self::isNonNegativeInt($quantity)
            || !self::isNonNegativeInt($unitPriceCents)
            || !self::isNonNegativeInt($itemTotalCents)
        ) {
            $issues[] = 'negative_amount';
        } elseif (!self::productEquals($quantity, $unitPriceCents, $itemTotalCents)) {
            $issues[] = 'item_total_mismatch';
        }

        return $issues;
    }

    /**
     * @param int<0, max> $quantity
     * @param int<0, max> $unitPriceCents
     * @param int<0, max> $itemTotalCents
     */
    private static function productEquals(int $quantity, int $unitPriceCents, int $itemTotalCents): bool
    {
        if ($quantity === 0) {
            return $itemTotalCents === 0;
        }

        return \intdiv($itemTotalCents, $quantity) === $unitPriceCents
            && $itemTotalCents % $quantity === 0;
    }

    /** @phpstan-assert-if-true int<0, max> $value */
    private static function isNonNegativeInt(mixed $value): bool
    {
        return \is_int($value) && $value >= 0;
    }
}
