namespace BrasilInterface.Crypto;

public sealed record CmsSignatureOptions
{
    public IReadOnlyList<string>? IntermediatesPem { get; init; }
    public IReadOnlyList<string>? RootsPem { get; init; }
    public string? Now { get; init; }
}

public sealed record CmsSignatureInfo(string Status, string CheckedAt, IReadOnlyList<CmsSignatureSigner> Signers);

public sealed record CmsSignatureSigner(
    string Status,
    string? FailureReason,
    string? CertificateFailure,
    IcpCertificateInfo? Certificate,
    string? ClaimedSigningTime,
    string? HashAlgorithm,
    IReadOnlyList<string> NotChecked);

public static class CmsSignature
{
    public const int MaxSignatureBytes = 1_048_576;
    public const int MaxSigners = 16;
    public const int MaxCertificates = 64;

    internal const string Function = "cmsSignature.inspect";

    /// <summary>A stack that overflows ends the process, so the check never runs on the stack of the caller.</summary>
    private const int StackBytes = 1_048_576;

    /// <summary>
    /// Checks a detached CMS signature (.p7s) against the content, and the certificate of each signer against the
    /// ICP-Brasil roots.
    /// </summary>
    /// <remarks>
    /// Nobody checked if a certificate was revoked (cancelled): read <see cref="CmsSignatureSigner.NotChecked"/>.
    /// <see cref="CmsSignatureSigner.ClaimedSigningTime"/> is only what the signer wrote. A certificate that expired
    /// before <see cref="CmsSignatureOptions.Now"/> fails (cmsSignature.R7). A caller with its own proof of when it had
    /// the file gives that date as <c>Now</c>. One person can sign twice: compare the CPFs, never count the signers.
    /// </remarks>
    /// <example><code>
    /// var info = CmsSignature.Inspect(File.ReadAllBytes("contract.pdf"), File.ReadAllBytes("contract.pdf.p7s"));
    /// if (info.Status != "signatures_ok_revocation_unchecked")
    /// {
    ///     throw new InvalidOperationException(info.Signers.First(s => s.FailureReason != null).FailureReason); // such as "content_mismatch"
    /// }
    /// string? cpf = info.Signers[0].Certificate!.Cpf;
    /// </code></example>
    public static CmsSignatureInfo Inspect(
        ReadOnlyMemory<byte> content, ReadOnlyMemory<byte> signature, CmsSignatureOptions? options = null)
    {
        // The task brings an exception to the thread of the caller; in a bare thread it would end the process.
        var check = new Task<CmsSignatureInfo>(
            () => CmsSignatureCheck.Inspect(content, signature, options ?? new CmsSignatureOptions()));
        var thread = new Thread(() => check.RunSynchronously(TaskScheduler.Default), StackBytes);
        thread.Start();
        thread.Join();
        return check.GetAwaiter().GetResult();
    }
}
