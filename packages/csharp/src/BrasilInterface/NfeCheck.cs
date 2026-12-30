using System.Numerics;

namespace BrasilInterface;

/// <summary>Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R4, DEC-451).</summary>
public static class NfeCheck
{
    /// <summary>
    /// Computes the expected NF-e total (<c>vNF</c>, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2).
    /// Raises invalid_input if any amount is negative.
    /// </summary>
    public static long ExpectedTotal(
        long productsTotalCents,
        long discountCents,
        long icmsDesonCents,
        long additionsCents)
    {
        if (productsTotalCents < 0 || discountCents < 0 || icmsDesonCents < 0 || additionsCents < 0)
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidInput,
                "nfeCheck.expectedTotal",
                "nfeCheck.R1",
                "nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents");
        }

        return productsTotalCents - discountCents - icmsDesonCents + additionsCents;
    }

    /// <summary>
    /// Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields,
    /// returning issue codes in fixed order (nfeCheck.R3).
    /// </summary>
    public static IReadOnlyList<string> Check(
        string? accessKey,
        string? issuerCnpj,
        string? recipientDocument,
        long productsTotalCents,
        long discountCents,
        long icmsDesonCents,
        long additionsCents,
        long invoiceTotalCents)
    {
        List<string> issues = [];
        bool keyValid = NfeKey.IsValid(accessKey);
        if (!keyValid)
        {
            issues.Add("invalid_access_key");
        }

        bool issuerValid = Cnpj.IsValid(issuerCnpj);
        if (!issuerValid)
        {
            issues.Add("invalid_issuer_cnpj");
        }

        if (keyValid && issuerValid)
        {
            string keyIssuer = NfeKey.GetInfo(accessKey).Issuer;
            string canonicalIssuer = Cnpj.Parse(issuerCnpj);
            if (keyIssuer != canonicalIssuer)
            {
                issues.Add("issuer_key_mismatch");
            }
        }

        if (recipientDocument is not null
            && Normalise.Trim(recipientDocument).Length > 0
            && !Cpf.IsValid(recipientDocument)
            && !Cnpj.IsValid(recipientDocument))
        {
            issues.Add("invalid_recipient_document");
        }

        bool amountsOk = productsTotalCents >= 0
            && discountCents >= 0
            && icmsDesonCents >= 0
            && additionsCents >= 0
            && invoiceTotalCents >= 0;
        if (!amountsOk)
        {
            issues.Add("negative_amount");
        }
        else
        {
            long expected = productsTotalCents - discountCents - icmsDesonCents + additionsCents;
            if (invoiceTotalCents != expected)
            {
                issues.Add("total_mismatch");
            }
        }

        return issues;
    }

    /// <summary>
    /// Checks NCM, CFOP, CST/CSOSN, and item total (<c>quantity * unitPriceCents == itemTotalCents</c>)
    /// of one NF-e item, returning issue codes in fixed order (nfeCheck.R4).
    /// </summary>
    public static IReadOnlyList<string> CheckItem(
        string? ncmCode,
        string? cfopCode,
        string? taxSituation,
        long quantity,
        long unitPriceCents,
        long itemTotalCents)
    {
        List<string> issues = [];
        if (!Ncm.IsValid(ncmCode))
        {
            issues.Add("invalid_ncm");
        }

        if (!Cfop.IsValid(cfopCode))
        {
            issues.Add("invalid_cfop");
        }

        if (!Cst.IsValid(taxSituation) && !Csosn.IsValid(taxSituation))
        {
            issues.Add("invalid_tax_situation");
        }

        if (quantity < 0 || unitPriceCents < 0 || itemTotalCents < 0)
        {
            issues.Add("negative_amount");
        }
        else if (new BigInteger(quantity) * new BigInteger(unitPriceCents) != new BigInteger(itemTotalCents))
        {
            issues.Add("item_total_mismatch");
        }

        return issues;
    }
}
