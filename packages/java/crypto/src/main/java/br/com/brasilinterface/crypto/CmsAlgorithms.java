package br.com.brasilinterface.crypto;

import java.io.IOException;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.Map;
import java.util.Set;
import org.bouncycastle.asn1.ASN1Encodable;
import org.bouncycastle.asn1.ASN1ObjectIdentifier;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.DERNull;
import org.bouncycastle.asn1.cms.CMSAlgorithmProtection;
import org.bouncycastle.asn1.nist.NISTObjectIdentifiers;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.asn1.x509.AlgorithmIdentifier;
import org.bouncycastle.asn1.x509.SubjectPublicKeyInfo;

/** The algorithms that a CMS signature may use (cmsSignature.R4). */
final class CmsAlgorithms {
  private static final Map<ASN1ObjectIdentifier, String> HASHES = Map.of(
      NISTObjectIdentifiers.id_sha256, "SHA-256",
      NISTObjectIdentifiers.id_sha384, "SHA-384",
      NISTObjectIdentifiers.id_sha512, "SHA-512");

  /** The signature OIDs that name a hash. The other one that is accepted is rsaEncryption. */
  private static final Map<ASN1ObjectIdentifier, String> RSA_WITH_HASH = Map.of(
      PKCSObjectIdentifiers.sha256WithRSAEncryption, "SHA-256",
      PKCSObjectIdentifiers.sha384WithRSAEncryption, "SHA-384",
      PKCSObjectIdentifiers.sha512WithRSAEncryption, "SHA-512");

  /** The list of cmsSignature.R4, in its order. */
  private static final Set<String> WEAK = Set.of(
      "1.2.840.113549.2.5", // MD5
      "1.2.840.113549.1.1.4", // MD5 with RSA
      "1.3.14.3.2.3", // MD5 with RSA
      "1.3.14.3.2.25", // MD5 with RSA
      "1.3.14.3.2.26", // SHA-1
      "1.2.840.113549.1.1.5", // SHA-1 with RSA
      "1.3.14.3.2.29", // SHA-1 with RSA
      "1.2.840.10040.4.3", // SHA-1 with DSA
      "1.3.14.3.2.27", // SHA-1 with DSA
      "1.2.840.10045.4.1", // SHA-1 with ECDSA
      "0.4.0.127.0.7.1.1.4.1.1"); // SHA-1 with ECDSA, plain

  private CmsAlgorithms() {}

  /** Null for a hash that is not accepted. */
  static String hashName(ASN1ObjectIdentifier hash) {
    return HASHES.get(hash);
  }

  /** The digest of the bytes, or null for a hash that is not accepted. */
  static byte[] digest(ASN1ObjectIdentifier hash, byte[] bytes) {
    String name = HASHES.get(hash);
    if (name == null) return null;
    try {
      return MessageDigest.getInstance(name).digest(bytes);
    } catch (GeneralSecurityException ex) {
      throw new IllegalStateException(ex); // every Java platform has the three
    }
  }

  /** The failureReason for the two algorithms of a signer, or null when they are accepted. */
  static String failure(ASN1ObjectIdentifier hash, ASN1ObjectIdentifier signature) {
    if (WEAK.contains(hash.getId()) || WEAK.contains(signature.getId())) return "weak_algorithm";
    String name = HASHES.get(hash);
    boolean accepted = name != null
        && (PKCSObjectIdentifiers.rsaEncryption.equals(signature) || name.equals(RSA_WITH_HASH.get(signature)));
    return accepted ? null : "unsupported_algorithm";
  }

  static boolean keyAccepted(SubjectPublicKeyInfo key) {
    try {
      return PKCSObjectIdentifiers.rsaEncryption.equals(key.getAlgorithm().getAlgorithm()) && Algorithms.rsaAllowed(key);
    } catch (IOException | RuntimeException ex) {
      return false;
    }
  }

  /** RFC 6211: the attribute has the algorithms of the signer, and a signature one, never a MAC one. */
  static boolean protects(ASN1Encodable value, AlgorithmIdentifier hash, AlgorithmIdentifier signature) {
    CMSAlgorithmProtection protection = CMSAlgorithmProtection.getInstance(value);
    return same(hash, protection.getDigestAlgorithm())
        && protection.getSignatureAlgorithm() != null
        && same(signature, protection.getSignatureAlgorithm());
  }

  private static boolean same(AlgorithmIdentifier one, AlgorithmIdentifier other) {
    return one.getAlgorithm().equals(other.getAlgorithm()) && parameters(one).equals(parameters(other));
  }

  /** Absent parameters equal a NULL. */
  private static ASN1Primitive parameters(AlgorithmIdentifier algorithm) {
    return algorithm.getParameters() == null ? DERNull.INSTANCE : algorithm.getParameters().toASN1Primitive();
  }
}
