package br.com.brasilinterface.crypto;

public final class CmsSign {
  public static final int MAX_PFX_BYTES = 262_144;
  public static final int MAX_PASSWORD_BYTES = 1_024;

  private CmsSign() {}

  public record Input(byte[] content, byte[] pfx, String password, String hashAlgorithm) {
    public Input(byte[] content, byte[] pfx, String password) {
      this(content, pfx, password, "SHA-256");
    }

    @Override
    public String toString() {
      return "Input[content=<" + (content == null ? 0 : content.length) + " bytes>, pfx=<redacted>, password=<redacted>, hashAlgorithm=" + hashAlgorithm + "]";
    }
  }

  public record Signature(
      byte[] signature,
      String format,
      String hashAlgorithm,
      String signerSubject,
      String signerSerialNumber) {}

  /**
   * Signs the content with an A1 .pfx and returns a detached CMS signature in DER.
   *
   * <p>It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
   * certificate first with {@link IcpCertificate#inspect}. It takes the certificate as PEM:
   * {@code openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem}
   *
   * <pre>{@code
   * var options = new IcpCertificate.Options(intermediates, null, null, IcpCertificate.Purpose.SIGNING);
   * var info = IcpCertificate.inspect(certPem, options);
   * if (!info.chainValid()) {
   *   throw new IllegalStateException(info.failureReason()); // such as "expired"
   * }
   * var signed = CmsSign.sign(new CmsSign.Input(content, pfx, password));
   * }</pre>
   */
  public static Signature sign(Input input) {
    return OwnStack.call("cmsSign.sign", () -> CmsSigner.sign(input));
  }
}
