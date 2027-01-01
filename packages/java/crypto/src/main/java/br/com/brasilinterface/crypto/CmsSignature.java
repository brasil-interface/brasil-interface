package br.com.brasilinterface.crypto;

import java.util.List;

public final class CmsSignature {
  public static final int MAX_SIGNATURE_BYTES = 1_048_576;
  public static final int MAX_SIGNERS = 16;
  public static final int MAX_CERTIFICATES = 64;

  static final String FUNCTION = "cmsSignature.inspect";

  private CmsSignature() {}

  public record Options(List<String> intermediatesPem, List<String> rootsPem, String now) {
    public Options {
      intermediatesPem = copy(intermediatesPem, "intermediatesPem");
      rootsPem = copy(rootsPem, "rootsPem");
    }

    private static List<String> copy(List<String> pems, String field) {
      if (pems == null) return List.of();
      if (pems.stream().anyMatch(p -> p == null)) throw badOption(field);
      return List.copyOf(pems);
    }
  }

  public record Info(String status, String checkedAt, List<Signer> signers) {}

  public record Signer(
      String status,
      String failureReason,
      String certificateFailure,
      IcpCertificate.Info certificate,
      String claimedSigningTime,
      String hashAlgorithm,
      List<String> notChecked) {}

  /**
   * Checks a detached CMS signature (.p7s) against the content, and the certificate of each signer
   * against the ICP-Brasil roots.
   *
   * <p>Revocation is not checked, and {@code claimedSigningTime} is only what the signer wrote. A
   * certificate that expired before {@code now} fails (cmsSignature.R7). A caller with its own proof of
   * when it had the file gives that date as {@code now}.
   */
  public static Info inspect(byte[] content, byte[] signature, Options options) {
    return OwnStack.call(FUNCTION, () -> CmsSignatureCheck.inspect(content, signature, options));
  }

  static BrasilInterfaceCryptoException badOption(String field) {
    return badOption(field, "must be PEM certificates", "C-OPT-2");
  }

  static BrasilInterfaceCryptoException badOption(String field, String message, String rule) {
    return new BrasilInterfaceCryptoException(
        BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
        FUNCTION,
        field + " " + message,
        rule,
        field);
  }
}
