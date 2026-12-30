package br.com.brasilinterface.crypto;

import java.io.ByteArrayInputStream;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.Certificate;
import java.security.cert.X509Certificate;
import java.security.interfaces.RSAPrivateKey;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.List;
import java.util.Map;
import javax.security.auth.x500.X500Principal;
import org.bouncycastle.cert.jcajce.JcaCertStore;
import org.bouncycastle.cms.CMSProcessableByteArray;
import org.bouncycastle.cms.CMSSignedData;
import org.bouncycastle.cms.CMSSignedDataGenerator;
import org.bouncycastle.cms.jcajce.JcaSignerInfoGeneratorBuilder;
import org.bouncycastle.operator.ContentSigner;
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder;
import org.bouncycastle.operator.jcajce.JcaDigestCalculatorProviderBuilder;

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
  }

  public record Signature(
      byte[] signature,
      String format,
      String hashAlgorithm,
      String signerSubject,
      String signerSerialNumber) {}

  public static Signature sign(Input input) {
    if (input == null || input.content() == null || input.content().length == 0) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "content", "cmsSign.R1", "content must not be empty");
    }
    if (input.pfx() == null || input.pfx().length == 0) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R1", "pfx must not be empty");
    }
    if (input.pfx().length > MAX_PFX_BYTES) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R1", "pfx exceeds maximum size");
    }
    String pw = input.password() == null ? "" : input.password();
    if (pw.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > MAX_PASSWORD_BYTES) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSign.sign", "password", "cmsSign.R1", "password exceeds maximum size");
    }
    String hashAlg = input.hashAlgorithm() == null ? "SHA-256" : input.hashAlgorithm();
    String sigAlg = SIG_ALGS.get(hashAlg);
    if (sigAlg == null) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT, "cmsSign.sign", "hash_algorithm", "cmsSign.R4", "unsupported hash algorithm");
    }

    PrivateKey privateKey = null;
    X509Certificate signerCert = null;
    List<X509Certificate> chainCerts = new ArrayList<>();
    try {
      KeyStore ks = KeyStore.getInstance("PKCS12");
      char[] chars = pw.toCharArray();
      ks.load(new ByteArrayInputStream(input.pfx()), chars);
      Enumeration<String> aliases = ks.aliases();
      while (aliases.hasMoreElements()) {
        String alias = aliases.nextElement();
        if (ks.isKeyEntry(alias)) {
          privateKey = (PrivateKey) ks.getKey(alias, chars);
          Certificate[] chain = ks.getCertificateChain(alias);
          if (chain != null && chain.length > 0 && chain[0] instanceof X509Certificate x0) {
            signerCert = x0;
            for (Certificate c : chain) {
              if (c instanceof X509Certificate xc) {
                chainCerts.add(xc);
              }
            }
          }
          break;
        }
      }
    } catch (Exception ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R2", "failed to open PKCS#12 container");
    }

    if (privateKey == null || signerCert == null) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R2", "PKCS#12 missing key or certificate");
    }
    if (privateKey instanceof RSAPrivateKey rsa && rsa.getModulus().bitLength() < 2048) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R3", "signing key is weaker than RSA-2048");
    }

    try {
      CMSSignedDataGenerator gen = new CMSSignedDataGenerator();
      ContentSigner signer = new JcaContentSignerBuilder(sigAlg).build(privateKey);
      gen.addSignerInfoGenerator(
          new JcaSignerInfoGeneratorBuilder(new JcaDigestCalculatorProviderBuilder().build())
              .build(signer, signerCert));
      gen.addCertificates(new JcaCertStore(chainCerts));
      CMSSignedData signed = gen.generate(new CMSProcessableByteArray(input.content()), false);
      return new Signature(
          signed.getEncoded(),
          "cms_detached_der",
          hashAlg,
          signerCert.getSubjectX500Principal().getName(X500Principal.RFC2253),
          signerCert.getSerialNumber().toString(16));
    } catch (Exception ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, "cmsSign.sign", "pfx", "cmsSign.R5", "failed to sign CMS payload");
    }
  }
}
