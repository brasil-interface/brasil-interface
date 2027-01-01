package br.com.brasilinterface.crypto;

import java.io.IOException;
import java.math.BigInteger;
import java.security.cert.CertificateEncodingException;
import java.security.cert.X509Certificate;
import java.util.Set;
import org.bouncycastle.asn1.ASN1ObjectIdentifier;
import org.bouncycastle.asn1.pkcs.RSAPublicKey;
import org.bouncycastle.asn1.pkcs.RSASSAPSSparams;
import org.bouncycastle.asn1.x509.AlgorithmIdentifier;
import org.bouncycastle.asn1.x509.Certificate;
import org.bouncycastle.asn1.x509.SubjectPublicKeyInfo;

/**
 * The signature algorithms and keys a certificate chain may use (icpCertificate.R3). It is a list of what passes, read
 * from the certificate itself, because one algorithm has many names.
 */
final class Algorithms {
  private static final String RSA = "1.2.840.113549.1.1.1";
  private static final String RSA_PSS = "1.2.840.113549.1.1.10";
  private static final String MGF1 = "1.2.840.113549.1.1.8";
  private static final String EC = "1.2.840.10045.2.1";

  /** SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA. */
  private static final Set<String> SIGNATURES = Set.of(
      "1.2.840.113549.1.1.11", "1.2.840.113549.1.1.12", "1.2.840.113549.1.1.13",
      "1.2.840.10045.4.3.2", "1.2.840.10045.4.3.3", "1.2.840.10045.4.3.4");
  private static final Set<String> HASHES =
      Set.of("2.16.840.1.101.3.4.2.1", "2.16.840.1.101.3.4.2.2", "2.16.840.1.101.3.4.2.3");
  private static final Set<String> CURVES = Set.of("1.2.840.10045.3.1.7", "1.3.132.0.34", "1.3.132.0.35");
  private static final BigInteger LARGEST_EXPONENT = BigInteger.valueOf(4_294_967_295L);

  private Algorithms() {}

  static boolean signatureAllowed(X509Certificate cert) throws CertificateEncodingException {
    Certificate parsed = Certificate.getInstance(cert.getEncoded());
    AlgorithmIdentifier algorithm = parsed.getSignatureAlgorithm();
    if (!algorithm.equals(parsed.getTBSCertificate().getSignature())) {
      throw new IllegalArgumentException("two signature algorithms");
    }
    if (!algorithm.getAlgorithm().getId().equals(RSA_PSS)) return SIGNATURES.contains(algorithm.getAlgorithm().getId());
    if (algorithm.getParameters() == null) return false;
    RSASSAPSSparams params = RSASSAPSSparams.getInstance(algorithm.getParameters());
    AlgorithmIdentifier mask = params.getMaskGenAlgorithm();
    return HASHES.contains(params.getHashAlgorithm().getAlgorithm().getId())
        && mask.getAlgorithm().getId().equals(MGF1)
        && HASHES.contains(AlgorithmIdentifier.getInstance(mask.getParameters()).getAlgorithm().getId());
  }

  static boolean keyAllowed(X509Certificate cert) throws CertificateEncodingException, IOException {
    SubjectPublicKeyInfo info = Certificate.getInstance(cert.getEncoded()).getSubjectPublicKeyInfo();
    String algorithm = info.getAlgorithm().getAlgorithm().getId();
    if (algorithm.equals(EC)) {
      return info.getAlgorithm().getParameters() instanceof ASN1ObjectIdentifier curve && CURVES.contains(curve.getId());
    }
    if (!algorithm.equals(RSA) && !algorithm.equals(RSA_PSS)) return false;
    return rsaAllowed(info);
  }

  static boolean rsaAllowed(SubjectPublicKeyInfo info) throws IOException {
    RSAPublicKey key = RSAPublicKey.getInstance(info.parsePublicKey());
    BigInteger exponent = key.getPublicExponent();
    int bits = key.getModulus().bitLength();
    return bits >= 2048
        && bits <= 8192
        && exponent.compareTo(BigInteger.TWO) > 0
        && exponent.compareTo(LARGEST_EXPONENT) <= 0
        && exponent.testBit(0);
  }
}
