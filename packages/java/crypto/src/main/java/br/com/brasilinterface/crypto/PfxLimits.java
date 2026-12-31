package br.com.brasilinterface.crypto;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import org.bouncycastle.asn1.ASN1Integer;
import org.bouncycastle.asn1.ASN1OctetString;
import org.bouncycastle.asn1.ASN1Sequence;
import org.bouncycastle.asn1.pkcs.ContentInfo;
import org.bouncycastle.asn1.pkcs.EncryptedData;
import org.bouncycastle.asn1.pkcs.EncryptedPrivateKeyInfo;
import org.bouncycastle.asn1.pkcs.PBES2Parameters;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.asn1.pkcs.Pfx;
import org.bouncycastle.asn1.pkcs.SafeBag;
import org.bouncycastle.asn1.x509.AlgorithmIdentifier;

/** What a .pfx asks for, read before any key is derived from its password (cmsSign.R2). */
final class PfxLimits {
  private static final BigInteger MAX_KDF_ITERATIONS = BigInteger.valueOf(300_000);
  private static final BigInteger MAX_TOTAL_KDF_ITERATIONS = BigInteger.valueOf(1_000_000);

  private PfxLimits() {}

  /** Throws IllegalArgumentException when a count is over a cap or the file is malformed. */
  static void check(byte[] pfx) {
    Pfx file = Pfx.getInstance(pfx);
    List<BigInteger> counts = new ArrayList<>();
    if (file.getMacData() != null) {
      counts.add(file.getMacData().getIterationCount());
    }
    for (Object item : data(file.getAuthSafe())) {
      ContentInfo info = ContentInfo.getInstance(item);
      if (info.getContentType().equals(PKCSObjectIdentifiers.encryptedData)) {
        counts.add(iterations(EncryptedData.getInstance(info.getContent()).getEncryptionAlgorithm()));
        continue;
      }
      for (Object value : data(info)) {
        SafeBag bag = SafeBag.getInstance(value);
        if (bag.getBagId().equals(PKCSObjectIdentifiers.safeContentsBag)) {
          throw new IllegalArgumentException("nested safe contents");
        }
        if (bag.getBagId().equals(PKCSObjectIdentifiers.pkcs8ShroudedKeyBag)) {
          counts.add(iterations(EncryptedPrivateKeyInfo.getInstance(bag.getBagValue()).getEncryptionAlgorithm()));
        }
      }
    }
    BigInteger total = BigInteger.ZERO;
    for (BigInteger count : counts) {
      total = total.add(count);
      if (count.signum() <= 0 || count.compareTo(MAX_KDF_ITERATIONS) > 0) {
        throw new IllegalArgumentException("too many iterations");
      }
    }
    if (total.compareTo(MAX_TOTAL_KDF_ITERATIONS) > 0) {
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
    }
    return ASN1Integer.getInstance(ASN1Sequence.getInstance(algorithm.getParameters()).getObjectAt(1)).getValue();
  }

  /** The values inside the OCTET STRING of a ContentInfo of type data. */
  private static ASN1Sequence data(ContentInfo info) {
    if (!info.getContentType().equals(PKCSObjectIdentifiers.data)) {
      throw new IllegalArgumentException("not data");
    }
    return ASN1Sequence.getInstance(ASN1OctetString.getInstance(info.getContent()).getOctets());
  }
}
