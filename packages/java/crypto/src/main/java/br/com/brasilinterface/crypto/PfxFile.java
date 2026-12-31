package br.com.brasilinterface.crypto;

import java.io.IOException;
import java.math.BigInteger;
import java.security.interfaces.RSAPrivateCrtKey;
import java.util.ArrayList;
import java.util.List;
import org.bouncycastle.asn1.ASN1Integer;
import org.bouncycastle.asn1.ASN1Sequence;
import org.bouncycastle.asn1.pkcs.ContentInfo;
import org.bouncycastle.asn1.pkcs.EncryptedData;
import org.bouncycastle.asn1.pkcs.PBES2Parameters;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.asn1.pkcs.Pfx;
import org.bouncycastle.asn1.pkcs.PrivateKeyInfo;
import org.bouncycastle.asn1.pkcs.RSAPublicKey;
import org.bouncycastle.asn1.x509.AlgorithmIdentifier;
import org.bouncycastle.asn1.x509.SubjectPublicKeyInfo;
import org.bouncycastle.cert.X509CertificateHolder;
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter;
import org.bouncycastle.jce.provider.BouncyCastleProvider;
import org.bouncycastle.operator.InputDecryptorProvider;
import org.bouncycastle.pkcs.PKCS12PfxPdu;
import org.bouncycastle.pkcs.PKCS12SafeBag;
import org.bouncycastle.pkcs.PKCS12SafeBagFactory;
import org.bouncycastle.pkcs.PKCS8EncryptedPrivateKeyInfo;
import org.bouncycastle.pkcs.jcajce.JcePKCS12MacCalculatorBuilderProvider;
import org.bouncycastle.pkcs.jcajce.JcePKCSPBEInputDecryptorProviderBuilder;

/**
 * The one private key and the certificates of a .pfx (cmsSign.R2). A Java KeyStore is not used: it
 * keeps only the last of two keys with the same name, and pairs keys and certificates by ids that can lie.
 */
final class PfxFile {
  private static final BigInteger MAX_KDF_ITERATIONS = BigInteger.valueOf(600_000);
  private static final BigInteger MAX_TOTAL_KDF_ITERATIONS = BigInteger.valueOf(2_000_000);

  private final InputDecryptorProvider decryptor;
  private BigInteger total = BigInteger.ZERO;

  record Contents(PrivateKeyInfo key, List<X509CertificateHolder> certificates) {}

  private PfxFile(InputDecryptorProvider decryptor) {
    this.decryptor = decryptor;
  }

  /** Throws when the file is malformed, breaks a limit or does not have one private key. */
  static Contents open(byte[] pfx, char[] password) throws Exception {
    BouncyCastleProvider provider = new BouncyCastleProvider();
    return new PfxFile(new JcePKCSPBEInputDecryptorProviderBuilder().setProvider(provider).build(password))
        .read(Pfx.getInstance(pfx), password, provider);
  }

  private Contents read(Pfx pfx, char[] password, BouncyCastleProvider provider) throws Exception {
    // PBMAC1 has a count of its own, and the libraries differ on it.
    if (pfx.getMacData() == null
        || pfx.getMacData().getMac().getAlgorithmId().getAlgorithm().equals(PKCSObjectIdentifiers.id_PBMAC1)) {
      throw new IllegalArgumentException("no MAC, or one with a count of its own");
    }
    spend(pfx.getMacData().getIterationCount());
    PKCS12PfxPdu file = new PKCS12PfxPdu(pfx);
    if (!file.isMacValid(new JcePKCS12MacCalculatorBuilderProvider().setProvider(provider), password)) {
      throw new IllegalArgumentException("wrong password");
    }
    List<PrivateKeyInfo> keys = new ArrayList<>();
    List<X509CertificateHolder> certificates = new ArrayList<>();
    JcaX509CertificateConverter converter = new JcaX509CertificateConverter();
    for (ContentInfo info : file.getContentInfos()) {
      for (PKCS12SafeBag bag : bags(info)) {
        Object value = bag.getBagValue();
        if (value instanceof PKCS8EncryptedPrivateKeyInfo encrypted) {
          spend(iterations(encrypted.getEncryptionAlgorithm()));
          keys.add(encrypted.decryptPrivateKeyInfo(decryptor));
        } else if (value instanceof PrivateKeyInfo key) {
          keys.add(key);
        } else if (value instanceof X509CertificateHolder certificate) {
          // BouncyCastle reads a certificate loosely; this throws when Java cannot read it.
          converter.getCertificate(certificate);
          IcpCertificateCheck.checkCrlNames(certificate);
          certificates.add(certificate);
        } else if (bag.getType().equals(PKCSObjectIdentifiers.safeContentsBag)) {
          throw new IllegalArgumentException("nested safe contents");
        }
      }
    }
    if (keys.size() != 1) {
      throw new IllegalArgumentException("not one private key");
    }
    return new Contents(keys.get(0), certificates);
  }

  private PKCS12SafeBag[] bags(ContentInfo info) throws Exception {
    if (!info.getContentType().equals(PKCSObjectIdentifiers.encryptedData)) {
      return new PKCS12SafeBagFactory(info).getSafeBags();
    }
    spend(iterations(EncryptedData.getInstance(info.getContent()).getEncryptionAlgorithm()));
    return new PKCS12SafeBagFactory(info, decryptor).getSafeBags();
  }

  /** The certificate with the public key of this private key, or null. */
  static X509CertificateHolder certificateOf(RSAPrivateCrtKey key, List<X509CertificateHolder> certificates) {
    RSAPublicKey want = new RSAPublicKey(key.getModulus(), key.getPublicExponent());
    for (X509CertificateHolder certificate : certificates) {
      var info = certificate.getSubjectPublicKeyInfo();
      if (info.getAlgorithm().getAlgorithm().equals(PKCSObjectIdentifiers.rsaEncryption)
          && want.toASN1Primitive().equals(parsed(info))) {
        return certificate;
      }
    }
    return null;
  }

  private static Object parsed(SubjectPublicKeyInfo info) {
    try {
      return info.parsePublicKey();
    } catch (IOException e) {
      return null;
    }
  }

  /** Counts a key derivation before it runs, and throws when it goes over a cap. */
  private void spend(BigInteger count) {
    total = total.add(count);
    if (count.signum() <= 0
        || count.compareTo(MAX_KDF_ITERATIONS) > 0
        || total.compareTo(MAX_TOTAL_KDF_ITERATIONS) > 0) {
      throw new IllegalArgumentException("too many iterations");
    }
  }

  private static BigInteger iterations(AlgorithmIdentifier given) {
    AlgorithmIdentifier algorithm = given;
    if (algorithm.getAlgorithm().equals(PKCSObjectIdentifiers.id_PBES2)) {
      algorithm = AlgorithmIdentifier.getInstance(
          PBES2Parameters.getInstance(algorithm.getParameters()).getKeyDerivationFunc());
      if (!algorithm.getAlgorithm().equals(PKCSObjectIdentifiers.id_PBKDF2)) {
        throw new IllegalArgumentException("unknown key derivation");
      }
    } else if (!algorithm.getAlgorithm().on(PKCSObjectIdentifiers.pkcs_12PbeIds)) {
      // PKCS#5 PBES1: it would read the NUL that CmsSign passes for an empty password as a password.
      throw new IllegalArgumentException("unknown encryption");
    }
    return ASN1Integer.getInstance(ASN1Sequence.getInstance(algorithm.getParameters()).getObjectAt(1)).getValue();
  }
}
