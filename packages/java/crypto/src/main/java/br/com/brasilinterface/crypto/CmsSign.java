package br.com.brasilinterface.crypto;

import java.security.interfaces.RSAPrivateCrtKey;
import java.util.Map;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.cert.X509CertificateHolder;
import org.bouncycastle.cms.CMSProcessableByteArray;
import org.bouncycastle.cms.CMSSignedData;
import org.bouncycastle.cms.CMSSignedDataGenerator;
import org.bouncycastle.cms.jcajce.JcaSignerInfoGeneratorBuilder;
import org.bouncycastle.openssl.jcajce.JcaPEMKeyConverter;
import org.bouncycastle.operator.ContentSigner;
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder;
import org.bouncycastle.operator.jcajce.JcaDigestCalculatorProviderBuilder;
import org.bouncycastle.util.CollectionStore;

public final class CmsSign {
  public static final int MAX_PFX_BYTES = 262_144;
  public static final int MAX_PASSWORD_BYTES = 1_024;

  private static final Map<String, String> SIG_ALGS = Map.of(
      "SHA-256", "SHA256withRSA",
      "SHA-384", "SHA384withRSA",
      "SHA-512", "SHA512withRSA");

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
    if (input == null || input.content() == null || input.content().length == 0) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "content must not be empty", "cmsSign.R1", "content");
    }
    if (input.pfx() == null || input.pfx().length == 0) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx must not be empty", "cmsSign.R1", "pfx");
    }
    if (input.pfx().length > MAX_PFX_BYTES) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx exceeds maximum size", "cmsSign.R1", "pfx");
    }
    String pw = input.password() == null ? "" : input.password();
    if (pw.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > MAX_PASSWORD_BYTES) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSign.sign", "password exceeds maximum size", "cmsSign.R1", "password");
    }
    if (pw.indexOf('\0') >= 0) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSign.sign", "password must not have a NUL character", "cmsSign.R1", "password");
    }
    String hashAlg = input.hashAlgorithm() == null ? "SHA-256" : input.hashAlgorithm();
    String sigAlg = SIG_ALGS.get(hashAlg);
    if (sigAlg == null) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSign.sign", "unsupported hash algorithm", "cmsSign.R4", "hash_algorithm");
    }

    PfxFile.Contents file;
    // For an empty password, OpenSSL derives keys from the final NUL alone and BouncyCastle from
    // nothing. PBKDF2 and the PKCS#12 derivation pad with zeros, so one NUL here gives the keys of OpenSSL.
    char[] chars = pw.isEmpty() ? new char[1] : pw.toCharArray();
    try {
      file = PfxFile.open(input.pfx(), chars);
    } catch (Exception ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "failed to open PKCS#12 container", "cmsSign.R2", "pfx");
    } finally {
      java.util.Arrays.fill(chars, '\0');
    }

    // An RSA-PSS key can force a hash and a padding that the result would not tell.
    if (!PKCSObjectIdentifiers.rsaEncryption.equals(file.key().getPrivateKeyAlgorithm().getAlgorithm())) {
      throw notRsa();
    }
    RSAPrivateCrtKey rsa;
    try {
      rsa = (RSAPrivateCrtKey) new JcaPEMKeyConverter().getPrivateKey(file.key());
    } catch (Exception ex) {
      throw notRsa();
    }
    if (rsa.getModulus().bitLength() < 2048) {
      throw notRsa();
    }
    X509CertificateHolder signerCert = PfxFile.certificateOf(rsa, file.certificates());
    if (signerCert == null) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "PKCS#12 has no certificate for its private key", "cmsSign.R2", "pfx");
    }

    try {
      CMSSignedDataGenerator gen = new CMSSignedDataGenerator();
      ContentSigner signer = new JcaContentSignerBuilder(sigAlg).build(rsa);
      gen.addSignerInfoGenerator(
          new JcaSignerInfoGeneratorBuilder(new JcaDigestCalculatorProviderBuilder().build())
              .build(signer, signerCert));
      gen.addCertificates(new CollectionStore<>(file.certificates()));
      CMSSignedData signed = gen.generate(new CMSProcessableByteArray(input.content()), false);
      return new Signature(
          signed.getEncoded(),
          "cms_detached_der",
          hashAlg,
          SubjectName.format(signerCert.getSubject()),
          signerCert.getSerialNumber().toString(16));
    } catch (Exception ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "failed to sign CMS payload", "cmsSign.R5", "pfx");
    }
  }

  private static BrasilInterfaceCryptoException notRsa() {
    return new BrasilInterfaceCryptoException(
        BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "signing key must be RSA >= 2048 bits", "cmsSign.R3", "pfx");
  }
}
