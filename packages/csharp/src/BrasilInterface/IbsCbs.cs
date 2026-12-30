using System.Numerics;

namespace BrasilInterface;

/// <summary>Input fields for <see cref="IbsCbs.Calculate"/>: base amount in cents and rates in 1/10000 of a percent (ibsCbs.R1).</summary>
public sealed record IbsCbsInput(long BaseCents, long CbsRate, long IbsUfRate, long IbsMunRate, long ReductionRate);

/// <summary>Result of <see cref="IbsCbs.Calculate"/>: CBS, state IBS, municipal IBS, and totals in cents (ibsCbs.R3).</summary>
public sealed record IbsCbsResult(long CbsCents, long IbsUfCents, long IbsMunCents, long IbsTotalCents, long TotalCents);

/// <summary>Regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN rounding (ibsCbs.R1 to R3).</summary>
public static class IbsCbs
{
    private const long MaxRate = 1_000_000L;
    private static readonly BigInteger Scale = new(MaxRate);
    private static readonly BigInteger Two = new(2);

    /// <summary>Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding (ibsCbs.R1, R2).</summary>
    public static long EffectiveRate(long nominalRate, long reductionRate)
    {
        if (!IsValidRate(nominalRate) || !IsValidRate(reductionRate))
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidInput,
                "ibsCbs.effectiveRate",
                "ibsCbs.R1",
                "ibsCbs.effectiveRate: rates must be integers between 0 and 1000000");
        }

        return MulDivHalfEven(new BigInteger(nominalRate), new BigInteger(MaxRate - reductionRate));
    }

    /// <summary>Computes regular-regime CBS and IBS (UF + municipal) amounts in cents with HALF_EVEN rounding (ibsCbs.R1 to R3).</summary>
    public static IbsCbsResult Calculate(IbsCbsInput? fields)
    {
        if (fields is null)
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidArgument,
                "ibsCbs.calculate",
                "ibsCbs.R1",
                "ibsCbs.calculate: fields is required",
                "fields");
        }

        long baseCents = fields.BaseCents;
        long cbsRate = fields.CbsRate;
        long ibsUfRate = fields.IbsUfRate;
        long ibsMunRate = fields.IbsMunRate;
        long reductionRate = fields.ReductionRate;
        if (baseCents < 0
            || !IsValidRate(cbsRate)
            || !IsValidRate(ibsUfRate)
            || !IsValidRate(ibsMunRate)
            || !IsValidRate(reductionRate))
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidInput,
                "ibsCbs.calculate",
                "ibsCbs.R1",
                "ibsCbs.calculate: baseCents must be >= 0 and rates must be integers between 0 and 1000000");
        }

        BigInteger baseAmount = new(baseCents);
        long cbsCents = MulDivHalfEven(baseAmount, new BigInteger(EffectiveRate(cbsRate, reductionRate)));
        long ibsUfCents = MulDivHalfEven(baseAmount, new BigInteger(EffectiveRate(ibsUfRate, reductionRate)));
        long ibsMunCents = MulDivHalfEven(baseAmount, new BigInteger(EffectiveRate(ibsMunRate, reductionRate)));
        long ibsTotalCents = ibsUfCents + ibsMunCents;
        long totalCents = cbsCents + ibsTotalCents;

        return new IbsCbsResult(cbsCents, ibsUfCents, ibsMunCents, ibsTotalCents, totalCents);
    }

    private static bool IsValidRate(long value) => value >= 0 && value <= MaxRate;

    private static long MulDivHalfEven(BigInteger a, BigInteger b)
    {
        BigInteger q = BigInteger.DivRem(a * b, Scale, out BigInteger r);
        BigInteger twice = r * Two;
        if (twice > Scale || (twice == Scale && !q.IsEven))
        {
            q += BigInteger.One;
        }

        return (long)q;
    }
}
