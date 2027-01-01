using System.Globalization;
using System.Numerics;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>Input fields for <see cref="NfeCheck.Check(NfeCheckInput?)"/> (nfeCheck.R1 to nfeCheck.R3).</summary>
/// <param name="AccessKey">44-digit NF-e access key.</param>
/// <param name="IssuerCnpj">Issuer CNPJ (formatted or digits).</param>
/// <param name="RecipientDocument">Recipient CPF/CNPJ, or empty/null when absent.</param>
/// <param name="ProductsTotalCents">Total value of products in cents.</param>
/// <param name="DiscountCents">Total discount in cents.</param>
/// <param name="IcmsDesonCents">Total ICMS desonerado in cents.</param>
/// <param name="AdditionsCents">Sum of additions (vST + vFCPST + vFrete + vSeg + vOutro + vII + vIPI + vIPIDevol + vServ) in cents.</param>
/// <param name="InvoiceTotalCents">Reported invoice total (vNF) in cents.</param>
public sealed record NfeCheckInput(
    string? AccessKey,
    string? IssuerCnpj,
    string? RecipientDocument,
    long ProductsTotalCents,
    long DiscountCents,
    long IcmsDesonCents,
    long AdditionsCents,
    long InvoiceTotalCents);

/// <summary>Input fields for <see cref="NfeCheck.CheckItem(NfeCheckItemInput?)"/> (nfeCheck.R4).</summary>
/// <param name="NcmCode">8-digit NCM code.</param>
/// <param name="CfopCode">4-digit CFOP code.</param>
/// <param name="TaxSituation">CST or CSOSN code.</param>
/// <param name="Quantity">Item quantity (qCom, decimal 11v0-4).</param>
/// <param name="UnitPrice">Unit price (vUnCom, decimal 11v0-10).</param>
/// <param name="ItemTotalCents">Reported item total (vProd) in cents.</param>
public sealed record NfeCheckItemInput(
    string? NcmCode,
    string? CfopCode,
    string? TaxSituation,
    string? Quantity,
    string? UnitPrice,
    long ItemTotalCents);

/// <summary>Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R4, DEC-451).</summary>
public static class NfeCheck
{
    private static readonly BigInteger ItemScale = new(1_000_000_000_000L);
    private static readonly BigInteger Two = new(2);
    private static readonly Regex DecimalForm = new(@"\A([0-9]+)(?:\.([0-9]+))?\z", RegexOptions.CultureInvariant);
    /// <summary>
    /// Computes the expected NF-e total (<c>vNF</c>, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2).
    /// Raises invalid_input if any amount is negative. Does not apply the three official W16-10 exceptions
    /// (direct billing of new vehicles, imports with CFOP 3xxx, NT 2013/005 for <c>vICMSDeson</c>) or
    /// NT 2025.002's <c>W60</c> (<c>vNFTot</c> with IBS/CBS/IS).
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
    /// returning issue codes in fixed order (nfeCheck.R3). Does not apply the three official W16-10 exceptions
    /// (direct billing of new vehicles, imports with CFOP 3xxx, NT 2013/005 for <c>vICMSDeson</c>) or
    /// NT 2025.002's <c>W60</c> (<c>vNFTot</c> with IBS/CBS/IS).
    /// </summary>
    public static IReadOnlyList<string> Check(NfeCheckInput? fields)
    {
        if (fields is null)
        {
            throw BrasilInterfaceException.BadArgument("nfeCheck.check", "fields", "nfeCheck.R3", "fields must be a record");
        }

        string? accessKey = fields.AccessKey;
        string? issuerCnpj = fields.IssuerCnpj;
        string? recipientDocument = fields.RecipientDocument;
        long productsTotalCents = fields.ProductsTotalCents;
        long discountCents = fields.DiscountCents;
        long icmsDesonCents = fields.IcmsDesonCents;
        long additionsCents = fields.AdditionsCents;
        long invoiceTotalCents = fields.InvoiceTotalCents;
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
    /// Checks NCM, CFOP, CST/CSOSN, and item total (<c>qCom * vUnCom</c> vs <c>vProd</c> with R$ 0.01 tolerance per MOC 7.0 I11-10)
    /// of one NF-e item, returning issue codes in fixed order (nfeCheck.R4).
    /// </summary>
    public static IReadOnlyList<string> CheckItem(NfeCheckItemInput? fields)
    {
        if (fields is null)
        {
            throw BrasilInterfaceException.BadArgument("nfeCheck.checkItem", "fields", "nfeCheck.R4", "fields must be a record");
        }

        string? ncmCode = fields.NcmCode;
        string? cfopCode = fields.CfopCode;
        string? taxSituation = fields.TaxSituation;
        string? quantity = fields.Quantity;
        string? unitPrice = fields.UnitPrice;
        long itemTotalCents = fields.ItemTotalCents;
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

        BigInteger? qScaled = ParseDecimalScaled(quantity, 11, 4);
        BigInteger? uScaled = ParseDecimalScaled(unitPrice, 11, 10);
        if (qScaled is null || uScaled is null || itemTotalCents < 0)
        {
            issues.Add("invalid_amount");
        }
        else
        {
            BigInteger expectedCents = RoundHalfEvenDiv(qScaled.Value * uScaled.Value, ItemScale);
            BigInteger diff = BigInteger.Abs(expectedCents - new BigInteger(itemTotalCents));
            if (diff > BigInteger.One)
            {
                issues.Add("item_total_mismatch");
            }
        }

        return issues;
    }

    private static BigInteger? ParseDecimalScaled(string? value, int maxInt, int maxFrac)
    {
        if (value is null)
        {
            return null;
        }

        string s = Normalise.Trim(value);
        Match match = DecimalForm.Match(s);
        if (!match.Success)
        {
            return null;
        }

        string intPart = match.Groups[1].Value;
        string fracPart = match.Groups[2].Success ? match.Groups[2].Value : string.Empty;
        if (intPart.Length > maxInt || fracPart.Length > maxFrac)
        {
            return null;
        }

        return BigInteger.Parse(intPart + fracPart.PadRight(maxFrac, '0'), CultureInfo.InvariantCulture);
    }

    private static BigInteger RoundHalfEvenDiv(BigInteger numerator, BigInteger denom)
    {
        BigInteger q = BigInteger.DivRem(numerator, denom, out BigInteger r);
        BigInteger twice = r * Two;
        if (twice > denom || (twice == denom && !q.IsEven))
        {
            return q + BigInteger.One;
        }

        return q;
    }
}
