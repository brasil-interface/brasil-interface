package br.com.brasilinterface.crypto;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Base64;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.bouncycastle.asn1.ASN1Encodable;
import org.bouncycastle.asn1.ASN1GeneralizedTime;
import org.bouncycastle.asn1.ASN1ObjectIdentifier;
import org.bouncycastle.asn1.ASN1OctetString;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.ASN1Set;
import org.bouncycastle.asn1.ASN1UTCTime;
import org.bouncycastle.asn1.cms.AttributeTable;
import org.bouncycastle.asn1.cms.CMSAttributes;
import org.bouncycastle.asn1.cms.CMSObjectIdentifiers;
import org.bouncycastle.asn1.cms.ContentInfo;
import org.bouncycastle.asn1.cms.SignedData;
import org.bouncycastle.asn1.ess.ESSCertIDv2;
import org.bouncycastle.asn1.ess.SigningCertificateV2;
import org.bouncycastle.asn1.nist.NISTObjectIdentifiers;
import org.bouncycastle.asn1.oiw.OIWObjectIdentifiers;
import org.bouncycastle.asn1.pkcs.PKCSObjectIdentifiers;
import org.bouncycastle.asn1.pkcs.RSAPublicKey;
import org.bouncycastle.asn1.x509.Extension;
import org.bouncycastle.asn1.x509.SubjectPublicKeyInfo;
import org.bouncycastle.asn1.x9.X9ObjectIdentifiers;
import org.bouncycastle.cert.X509CertificateHolder;
import org.bouncycastle.cms.CMSException;
import org.bouncycastle.cms.CMSProcessableByteArray;
import org.bouncycastle.cms.CMSSignedData;
import org.bouncycastle.cms.SignerInformation;
import org.bouncycastle.cms.jcajce.JcaSimpleSignerInfoVerifierBuilder;
import org.bouncycastle.openssl.jcajce.JcaPEMKeyConverter;
import org.bouncycastle.operator.OperatorCreationException;
import org.bouncycastle.util.Store;

public final class CmsSignature {
  public static final int MAX_SIGNATURE_BYTES = 1_048_576;
  public static final int MAX_SIGNERS = 16;
  public static final int MAX_CERTIFICATES = 64;

  private static final String FUNCTION = "cmsSignature.inspect";

  private static final Map<ASN1ObjectIdentifier, String> HASHES = Map.of(
      NISTObjectIdentifiers.id_sha256, "SHA-256",
      NISTObjectIdentifiers.id_sha384, "SHA-384",
      NISTObjectIdentifiers.id_sha512, "SHA-512");

  /** The signature OIDs that name a hash. The other one that is accepted is rsaEncryption. */
  private static final Map<ASN1ObjectIdentifier, String> RSA_WITH_HASH = Map.of(
      PKCSObjectIdentifiers.sha256WithRSAEncryption, "SHA-256",
      PKCSObjectIdentifiers.sha384WithRSAEncryption, "SHA-384",
      PKCSObjectIdentifiers.sha512WithRSAEncryption, "SHA-512");

  private static final Set<ASN1ObjectIdentifier> WEAK = Set.of(
      PKCSObjectIdentifiers.md5,
      OIWObjectIdentifiers.idSHA1,
      PKCSObjectIdentifiers.md5WithRSAEncryption,
      PKCSObjectIdentifiers.sha1WithRSAEncryption,
      OIWObjectIdentifiers.sha1WithRSA,
      X9ObjectIdentifiers.id_dsa_with_sha1,
      X9ObjectIdentifiers.ecdsa_with_SHA1);

  private static final DateTimeFormatter ASN1_TIME =
      DateTimeFormatter.ofPattern("uuuuMMddHHmmss'Z'").withResolverStyle(ResolverStyle.STRICT);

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

  /** What the checks of one signer found. A failure without a claimed time came before the signature passed. */
  private record Outcome(
      String failureReason, String certificateFailure, IcpCertificate.Info certificate, String claimedSigningTime) {
    static Outcome failed(String reason) {
      return new Outcome(reason, null, null, null);
    }
  }

  /**
   * Checks a detached CMS signature (.p7s) against the content, and the certificate of each signer
   * against the ICP-Brasil roots.
   *
   * <p>Revocation is not checked, and {@code claimedSigningTime} is only what the signer wrote. A
   * certificate that expired before {@code now} fails (cmsSignature.R7). A caller with its own proof of
   * when it had the file gives that date as {@code now}.
   */
  public static Info inspect(byte[] content, byte[] signature, Options options) {
    Options opts = options == null ? new Options(null, null, null) : options;
    Instant now = IcpCertificate.parseNow(opts.now(), FUNCTION).truncatedTo(ChronoUnit.SECONDS);
    for (String root : opts.rootsPem()) {
      try {
        IcpCertificate.parseCert(root);
      } catch (BrasilInterfaceCryptoException ex) {
        throw badOption("rootsPem");
      }
    }
    if (content == null || content.length == 0) {
      throw badInput("content must not be empty", "R1", "content");
    }
    if (signature == null || signature.length > MAX_SIGNATURE_BYTES) {
      throw badInput("signature must have 1 to 1,048,576 bytes", "R1", "signature");
    }

    ContentInfo file;
    SignedData data;
    try {
      file = ContentInfo.getInstance(ASN1Primitive.fromByteArray(signature));
      if (!CMSObjectIdentifiers.signedData.equals(file.getContentType())) throw notCms();
      data = SignedData.getInstance(file.getContent());
      if (data == null) throw notCms();
    } catch (IOException | RuntimeException ex) {
      throw notCms();
    }
    if (data.getEncapContentInfo().getContent() != null) {
      throw badInput("signature must be detached", "R2", "signature");
    }
    if (!CMSObjectIdentifiers.data.equals(data.getEncapContentInfo().getContentType())) {
      throw badInput("content type must be id-data", "R2", "signature");
    }
    int signerCount = data.getSignerInfos().size();
    if (signerCount == 0 || signerCount > MAX_SIGNERS) {
      throw badInput("signature must have 1 to 16 signers", "R2", "signature");
    }
    if (data.getCertificates() != null && data.getCertificates().size() > MAX_CERTIFICATES) {
      throw badInput("signature has too many certificates", "R2", "signature");
    }

    List<SignerInformation> found;
    Store<X509CertificateHolder> certificates;
    try {
      CMSSignedData signed = new CMSSignedData(new CMSProcessableByteArray(content), file);
      found = List.copyOf(signed.getSignerInfos().getSigners());
      certificates = signed.getCertificates();
    } catch (CMSException | RuntimeException ex) {
      throw notCms();
    }

    List<Signer> signers = new ArrayList<>();
    for (SignerInformation signer : found) {
      signers.add(inspectSigner(signer, certificates, content, opts, now));
    }
    boolean ok = signers.stream().allMatch(s -> s.failureReason() == null);
    return new Info(ok ? "signatures_ok_revocation_unchecked" : "failed", now.toString(), List.copyOf(signers));
  }

  private static Signer inspectSigner(
      SignerInformation signer, Store<X509CertificateHolder> certificates, byte[] content, Options opts, Instant now) {
    ASN1Set raw = signer.toASN1Structure().getAuthenticatedAttributes();
    AttributeTable attributes = null;
    Outcome outcome;
    if (raw == null || raw.size() == 0) {
      outcome = Outcome.failed("no_signed_attributes");
    } else {
      try {
        attributes = signer.getSignedAttributes();
        outcome = check(signer, attributes, certificates, content, opts, now);
      } catch (RuntimeException ex) {
        // check() handles what it expects, so this is an attribute that the library cannot read.
        outcome = Outcome.failed("malformed_signed_attributes");
      }
    }

    List<String> notChecked = new ArrayList<>(List.of("revocation", "signing_time"));
    if (attributes == null || attributes.get(PKCSObjectIdentifiers.id_aa_signingCertificateV2) == null) {
      notChecked.add("certificate_binding");
    }
    if (attributes != null && attributes.get(PKCSObjectIdentifiers.id_aa_ets_sigPolicyId) != null) {
      notChecked.add("signature_policy");
    }
    ASN1Set unsigned = signer.toASN1Structure().getUnauthenticatedAttributes();
    if (unsigned != null && unsigned.size() > 0) {
      notChecked.add("unsigned_attributes");
    }
    boolean ok = outcome.failureReason() == null;
    return new Signer(
        ok ? "signature_ok_revocation_unchecked" : "failed",
        outcome.failureReason(),
        outcome.certificateFailure(),
        outcome.certificate(),
        outcome.claimedSigningTime(),
        ok ? HASHES.get(signer.getDigestAlgorithmID().getAlgorithm()) : null,
        List.copyOf(notChecked));
  }

  /** The checks of cmsSignature.R5, in its order. */
  private static Outcome check(
      SignerInformation signer,
      AttributeTable attributes,
      Store<X509CertificateHolder> certificates,
      byte[] content,
      Options opts,
      Instant now) {
    ASN1Encodable contentType = single(attributes, CMSAttributes.contentType);
    ASN1Encodable messageDigest = single(attributes, CMSAttributes.messageDigest);
    ASN1Encodable signingTime = single(attributes, CMSAttributes.signingTime);
    ASN1Encodable binding = single(attributes, PKCSObjectIdentifiers.id_aa_signingCertificateV2);
    if (!CMSObjectIdentifiers.data.equals(contentType) || !(messageDigest instanceof ASN1OctetString expected)) {
      return Outcome.failed("malformed_signed_attributes");
    }
    String claimedTime = signingTime == null ? null : readTime(signingTime);

    ASN1ObjectIdentifier hashOid = signer.getDigestAlgorithmID().getAlgorithm();
    ASN1ObjectIdentifier signatureOid = signer.toASN1Structure().getDigestEncryptionAlgorithm().getAlgorithm();
    if (WEAK.contains(hashOid) || WEAK.contains(signatureOid)) {
      return Outcome.failed("weak_algorithm");
    }
    String hash = HASHES.get(hashOid);
    if (hash == null
        || !(PKCSObjectIdentifiers.rsaEncryption.equals(signatureOid) || hash.equals(RSA_WITH_HASH.get(signatureOid)))) {
      return Outcome.failed("unsupported_algorithm");
    }

    Set<X509CertificateHolder> named = new LinkedHashSet<>(certificates.getMatches(signer.getSID()));
    // For a certificate without the extension, the library compares a hash of its key instead.
    if (signer.getSID().getSubjectKeyIdentifier() != null) {
      named.removeIf(c -> c.getExtension(Extension.subjectKeyIdentifier) == null);
    }
    if (named.isEmpty()) return Outcome.failed("signer_certificate_missing");
    if (named.size() > 1) return Outcome.failed("signer_certificate_ambiguous");
    X509CertificateHolder certificate = named.iterator().next();
    if (!isRsaOf2048(certificate.getSubjectPublicKeyInfo())) return Outcome.failed("unsupported_algorithm");

    if (!MessageDigest.isEqual(digest(hash, content), expected.getOctets())) {
      return Outcome.failed("content_mismatch");
    }
    if (!signatureMatches(signer, certificate)) return Outcome.failed("signature_mismatch");

    String bindingFailure = binding == null ? null : bindingFailure(binding, certificate);
    if (bindingFailure != null) return new Outcome(bindingFailure, null, null, claimedTime);

    List<String> intermediates = new ArrayList<>(opts.intermediatesPem());
    for (X509CertificateHolder other : certificates.getMatches(null)) {
      if (!other.equals(certificate)) intermediates.add(toPem(other));
    }
    IcpCertificate.Info info;
    try {
      info = IcpCertificate.inspect(
          toPem(certificate),
          new IcpCertificate.Options(intermediates, opts.rootsPem(), null, IcpCertificate.Purpose.SIGNING),
          now);
    } catch (RuntimeException ex) {
      return new Outcome("certificate_not_accepted", "invalid_chain", null, claimedTime);
    }
    if (!info.chainValid()) {
      return new Outcome("certificate_not_accepted", info.failureReason(), null, claimedTime);
    }
    return new Outcome(null, null, info, claimedTime);
  }

  /** The value of an attribute, or null when it is not there. Throws when it comes twice or has not one value. */
  private static ASN1Encodable single(AttributeTable attributes, ASN1ObjectIdentifier type) {
    if (attributes.get(type) == null) return null;
    if (attributes.getAll(type).size() != 1 || attributes.get(type).getAttrValues().size() != 1) {
      throw new IllegalArgumentException("attribute must come once, with one value");
    }
    return attributes.get(type).getAttrValues().getObjectAt(0);
  }

  /** RFC 5652 11.3: in UTC, with seconds and no fraction. A UTCTime is of 1950 to 2049. */
  private static String readTime(ASN1Encodable value) {
    String time;
    if (value instanceof ASN1UTCTime utc) {
      time = (utc.toString().charAt(0) >= '5' ? "19" : "20") + utc;
    } else {
      time = ASN1GeneralizedTime.getInstance(value).getTimeString();
    }
    try {
      return LocalDateTime.parse(time, ASN1_TIME).toInstant(ZoneOffset.UTC).toString();
    } catch (DateTimeParseException ex) {
      throw new IllegalArgumentException("signingTime is not a time in UTC");
    }
  }

  private static boolean isRsaOf2048(SubjectPublicKeyInfo key) {
    try {
      return PKCSObjectIdentifiers.rsaEncryption.equals(key.getAlgorithm().getAlgorithm())
          && RSAPublicKey.getInstance(key.parsePublicKey()).getModulus().bitLength() >= 2048;
    } catch (IOException | RuntimeException ex) {
      return false;
    }
  }

  private static boolean signatureMatches(SignerInformation signer, X509CertificateHolder certificate) {
    try {
      // By key: a verifier made from the certificate also checks it at the time that the signer claims (R7).
      var key = new JcaPEMKeyConverter().getPublicKey(certificate.getSubjectPublicKeyInfo());
      return signer.verify(new JcaSimpleSignerInfoVerifierBuilder().build(key));
    } catch (CMSException | IOException | OperatorCreationException | RuntimeException ex) {
      return false;
    }
  }

  private static String bindingFailure(ASN1Encodable binding, X509CertificateHolder certificate) {
    try {
      ESSCertIDv2 id = SigningCertificateV2.getInstance(binding).getCerts()[0];
      String hash = HASHES.get(id.getHashAlgorithm().getAlgorithm());
      if (hash == null) return "unsupported_algorithm";
      if (MessageDigest.isEqual(digest(hash, certificate.getEncoded()), id.getCertHash())) return null;
    } catch (IOException | RuntimeException ex) {
      // An attribute that cannot be read binds no certificate.
    }
    return "signer_certificate_mismatch";
  }

  private static byte[] digest(String hash, byte[] bytes) {
    try {
      return MessageDigest.getInstance(hash).digest(bytes);
    } catch (GeneralSecurityException ex) {
      throw new IllegalStateException(ex); // every Java platform has the three
    }
  }

  private static String toPem(X509CertificateHolder certificate) {
    try {
      return "-----BEGIN CERTIFICATE-----\n"
          + Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII)).encodeToString(certificate.getEncoded())
          + "\n-----END CERTIFICATE-----\n";
    } catch (IOException ex) {
      throw new IllegalStateException(ex);
    }
  }

  private static BrasilInterfaceCryptoException notCms() {
    return badInput("signature is not one CMS SignedData", "R1", "signature");
  }

  private static BrasilInterfaceCryptoException badInput(String message, String rule, String field) {
    return new BrasilInterfaceCryptoException(
        BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT, FUNCTION, message, "cmsSignature." + rule, field);
  }

  private static BrasilInterfaceCryptoException badOption(String field) {
    return new BrasilInterfaceCryptoException(
        BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
        FUNCTION,
        field + " must be PEM certificates",
        "C-OPT-2",
        field);
  }
}
