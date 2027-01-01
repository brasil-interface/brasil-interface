package br.com.brasilinterface.crypto;

import br.com.brasilinterface.crypto.IcpCertificate.Info;
import br.com.brasilinterface.crypto.IcpCertificate.Options;
import br.com.brasilinterface.crypto.IcpCertificate.Purpose;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.cert.CRL;
import java.security.cert.CRLSelector;
import java.security.cert.CertPathBuilder;
import java.security.cert.CertPathBuilderException;
import java.security.cert.CertPathValidatorException;
import java.security.cert.CertSelector;
import java.security.cert.CertStore;
import java.security.cert.CertStoreException;
import java.security.cert.CertStoreSpi;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.CollectionCertStoreParameters;
import java.security.cert.PKIXBuilderParameters;
import java.security.cert.PKIXCertPathBuilderResult;
import java.security.cert.PKIXCertPathChecker;
import java.security.cert.TrustAnchor;
import java.security.cert.X509CertSelector;
import java.security.cert.X509Certificate;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Date;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.bouncycastle.asn1.ASN1OctetString;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.x509.BasicConstraints;
import org.bouncycastle.asn1.x509.CRLDistPoint;
import org.bouncycastle.asn1.x509.DistributionPoint;
import org.bouncycastle.asn1.x509.DistributionPointName;
import org.bouncycastle.asn1.x509.Extension;
import org.bouncycastle.cert.X509CertificateHolder;
import org.bouncycastle.cert.jcajce.JcaX509CertificateHolder;

/** What {@link IcpCertificate#inspect} runs. */
final class IcpCertificateCheck {
  private static final String OID_BASIC_CONSTRAINTS = "2.5.29.19";
  private static final String OID_KEY_USAGE = "2.5.29.15";
  private static final String OID_NAME_CONSTRAINTS = "2.5.29.30";
  private static final String OID_POLICY_CONSTRAINTS = "2.5.29.36";
  private static final String OID_INHIBIT_ANY_POLICY = "2.5.29.54";
  private static final String OID_SERVER_AUTH = "1.3.6.1.5.5.7.3.1";
  private static final String OID_CLIENT_AUTH = "1.3.6.1.5.5.7.3.2";
  /** icpCertificate.R3: the most CA certificates allowed between the certificate and the root. */
  private static final int MAX_CHAIN_CAS = 3;

  /** icpCertificate.R3: the JDK follows every route, so its search stops after this many issuer lookups. */
  private static final int MAX_ISSUER_LOOKUPS = 100;

  /** icpCertificate.R1: the longest PEM text that is read. */
  private static final int MAX_PEM_CHARS = 65_536;

  private static final String PEM_BEGIN = "-----BEGIN CERTIFICATE-----";
  private static final String PEM_END = "-----END CERTIFICATE-----";

  /** icpCertificate.R1: the most intermediates, and the most characters they can have together. */
  private static final int MAX_INTERMEDIATES = 128;
  private static final int MAX_INTERMEDIATES_CHARS = 524_288;

  private IcpCertificateCheck() {}

  static Info inspect(String certPem, Options options) {
    Options opts = options == null ? new Options(List.of(), List.of(), null, Purpose.ANY) : options;
    return inspect(certPem, opts, parseNow(opts.now(), IcpCertificate.FUNCTION));
  }

  /** The same, at a time already read from the options. */
  static Info inspect(String certPem, Options opts, Instant checkTime) {
    if (tooManyIntermediates(opts.intermediatesPem())) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
          IcpCertificate.FUNCTION,
          "intermediatesPem too long",
          "icpCertificate.R1",
          "intermediatesPem");
    }
    X509Certificate cert;
    Info info;
    boolean allowed;
    try {
      cert = readPem(certPem);
      info = readInfo(cert);
      allowed = allowed(cert);
    } catch (Exception malformed) { // the libraries throw many types, some when a field is read
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT,
          IcpCertificate.FUNCTION,
          "invalid PEM certificate",
          "icpCertificate.R1",
          null);
    }
    String failureReason = precheck(cert, info, allowed, checkTime, opts.purpose());
    if (failureReason == null) {
      failureReason = verifyChain(cert, opts.intermediatesPem(), opts.rootsPem(), checkTime);
    }
    boolean chainValid = failureReason == null;
    return new Info(
        info.kind(), info.cpf(), info.cnpj(), info.subject(), info.issuer(), info.serialNumber(), info.validFrom(),
        info.validUntil(), info.purposes(), chainValid, info.revocation(),
        chainValid ? "chain_ok_revocation_unchecked" : "invalid", failureReason);
  }

  /** Over a limit of icpCertificate.R1. */
  static boolean tooManyIntermediates(List<String> pems) {
    return pems.size() > MAX_INTERMEDIATES || pems.stream().mapToLong(String::length).sum() > MAX_INTERMEDIATES_CHARS;
  }

  /** Reads every field that is returned. The result of the chain is filled in later. */
  private static Info readInfo(X509Certificate cert) {
    String[] holder = IcpHolder.read(cert);
    return new Info(
        holder[0],
        holder[1],
        holder[2],
        cert.getSubjectX500Principal().getName(),
        cert.getIssuerX500Principal().getName(),
        cert.getSerialNumber().toString(16),
        cert.getNotBefore().toInstant().atOffset(ZoneOffset.UTC).toLocalDate().toString(),
        cert.getNotAfter().toInstant().atOffset(ZoneOffset.UTC).toLocalDate().toString(),
        extractPurposes(cert),
        false,
        "not_checked",
        "invalid",
        null);
  }

  static Instant parseNow(String now, String function) {
    if (now == null) {
      return Instant.now();
    }
    try {
      // The JDK takes a sign and the year 0000 too.
      if (!now.matches("(?!0000)[0-9]{4}-.*")) throw new DateTimeParseException("no year", now, 0);
      return LocalDate.parse(now).atStartOfDay(ZoneOffset.UTC).toInstant();
    } catch (DateTimeParseException ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
          function,
          "now must be YYYY-MM-DD",
          "C-SIG-10",
          "now");
    }
  }

  /** Reads the first PEM block of a text. */
  static X509Certificate readPem(String pem) throws CertificateException {
    int start = pem == null || pem.length() > MAX_PEM_CHARS ? -1 : pem.indexOf("-----BEGIN ");
    int end = start < 0 ? -1 : pem.indexOf(PEM_END, start);
    if (end < 0 || !pem.startsWith(PEM_BEGIN, start) || pem.lastIndexOf("-----BEGIN ", end) != start) {
      throw new CertificateException("no PEM certificate");
    }
    byte[] block = pem.substring(start, end + PEM_END.length()).getBytes(StandardCharsets.UTF_8);
    X509Certificate cert =
        (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(new ByteArrayInputStream(block));
    checkCrlNames(new JcaX509CertificateHolder(cert));
    return cert;
  }

  /**
   * Refuses a CRL address that is relative to the name of the issuer (icpCertificate.R1). Older versions of OpenSSL take
   * seconds and hundreds of megabytes to read many of them (CVE-2026-35189). ICP-Brasil uses only full addresses.
   */
  static void checkCrlNames(X509CertificateHolder cert) throws CertificateException {
    Extension points = cert.getExtension(Extension.cRLDistributionPoints);
    if (points == null) return;
    for (DistributionPoint point : CRLDistPoint.getInstance(points.getParsedValue()).getDistributionPoints()) {
      DistributionPointName name = point.getDistributionPoint();
      if (name != null && name.getType() == DistributionPointName.NAME_RELATIVE_TO_CRL_ISSUER) {
        throw new CertificateException("a relative CRL name");
      }
    }
  }

  private static boolean allowed(X509Certificate cert) throws CertificateException, IOException {
    return Algorithms.signatureAllowed(cert) && Algorithms.keyAllowed(cert);
  }

  private static String precheck(X509Certificate cert, Info info, boolean allowed, Instant now, Purpose purpose) {
    if (!allowed) return "weak_algorithm";
    if (!matchesPurpose(info.purposes(), purpose)) return "wrong_purpose";
    if (purpose == Purpose.SIGNING && isCaOrWebsite(cert)) return "wrong_purpose";
    if (now.isBefore(cert.getNotBefore().toInstant())) return "not_yet_valid";
    if (now.isAfter(cert.getNotAfter().toInstant())) return "expired";
    return null;
  }

  private static String verifyChain(
      X509Certificate cert, List<String> intermediatesPem, List<String> rootsPem, Instant now) {
    try {
      List<String> rootList = rootsPem.isEmpty() ? IcpRoots.DEFAULT_PEM : rootsPem;
      Set<TrustAnchor> anchors = new HashSet<>();
      for (String r : rootList) {
        anchors.add(new TrustAnchor(readPem(r), null));
      }
      List<X509Certificate> storeCerts = new ArrayList<>();
      storeCerts.add(cert);
      for (String im : intermediatesPem) {
        try {
          X509Certificate ca = readPem(im);
          readInfo(ca);
          if (allowed(ca) && holdsLimits(ca)) storeCerts.add(ca);
        } catch (Exception ignored) {
          // One that cannot be read, with an algorithm outside the list of icpCertificate.R3 or with limits the JDK
          // does not apply, is left out
        }
      }
      X509CertSelector target = new X509CertSelector();
      target.setCertificate(cert);
      PKIXBuilderParameters params = new PKIXBuilderParameters(anchors, target);
      params.addCertStore(
          new LimitedCertStore(CertStore.getInstance("Collection", new CollectionCertStoreParameters(storeCerts))));
      params.setRevocationEnabled(false);
      params.setDate(Date.from(now));
      params.setMaxPathLength(MAX_CHAIN_CAS);
      CriticalExtensionChecker critical = new CriticalExtensionChecker();
      params.addCertPathChecker(critical);
      PKIXCertPathBuilderResult res;
      try {
        res = (PKIXCertPathBuilderResult) CertPathBuilder.getInstance("PKIX").build(params);
      } catch (CertPathBuilderException ex) {
        if (critical.found) return "invalid_chain";
        for (X509Certificate c : storeCerts) {
          if (!c.equals(cert) && c.getSubjectX500Principal().equals(cert.getIssuerX500Principal())) {
            if (now.isAfter(c.getNotAfter().toInstant())) return "expired";
            if (now.isBefore(c.getNotBefore().toInstant())) return "not_yet_valid";
          }
        }
        throw ex;
      }
      // setMaxPathLength does not count CAs that have the same subject and issuer name.
      if (res.getCertPath().getCertificates().size() > MAX_CHAIN_CAS + 1) return "unknown_root";
      X509Certificate root = res.getTrustAnchor().getTrustedCert();
      if (!endsMatch(res.getCertPath().getCertificates(), root, cert, anchors)) return "unknown_root";
      // The others were checked before the search. The signature of the root is not checked.
      if (!Algorithms.keyAllowed(root)) return "weak_algorithm";
      if (now.isAfter(root.getNotAfter().toInstant())) return "expired";
      if (now.isBefore(root.getNotBefore().toInstant())) return "not_yet_valid";
      return null;
    } catch (SearchLimitException ex) {
      return "unknown_root";
    } catch (CertPathBuilderException ex) {
      for (Throwable t = ex; t != null; t = t.getCause()) {
        if (t instanceof CertPathValidatorException invalid) {
          if (invalid.getReason() == CertPathValidatorException.BasicReason.EXPIRED) return "expired";
          if (invalid.getReason() == CertPathValidatorException.BasicReason.NOT_YET_VALID) return "not_yet_valid";
        }
      }
      return "unknown_root";
    } catch (Exception ex) {
      return "invalid_chain";
    }
  }

  /**
   * Whether the JDK holds a chain to the limits of this CA (icpCertificate.R3). It skips an extension that is not
   * critical when it cannot read it, and inhibitAnyPolicy also when it can. RFC 5280 wants the two about policies
   * critical.
   */
  private static boolean holdsLimits(X509Certificate ca) throws IOException {
    Set<String> notCritical = ca.getNonCriticalExtensionOIDs();
    if (notCritical != null
        && (notCritical.contains(OID_POLICY_CONSTRAINTS) || notCritical.contains(OID_INHIBIT_ANY_POLICY))) {
      return false;
    }
    if (ca.getExtensionValue(OID_KEY_USAGE) != null && ca.getKeyUsage() == null) return false;
    byte[] names = ca.getExtensionValue(OID_NAME_CONSTRAINTS);
    if (names != null) {
      new X509CertSelector().setNameConstraints(ASN1OctetString.getInstance(names).getOctets()); // raises
    }
    return true;
  }


  /**
   * Notes an unknown critical extension on the given certificate or a CA the search tried. The JDK refuses that
   * certificate, but its error for the whole search does not say why.
   */
  private static final class CriticalExtensionChecker extends PKIXCertPathChecker {
    private boolean found;

    @Override
    public void init(boolean forward) {}

    @Override
    public boolean isForwardCheckingSupported() {
      return true;
    }

    @Override
    public Set<String> getSupportedExtensions() {
      return null;
    }

    @Override
    public void check(Certificate cert, Collection<String> unresolved) {
      found |= ((X509Certificate) cert).hasUnsupportedCriticalExtension();
    }

    /** The JDK checks with copies, which must note it here. */
    @Override
    public Object clone() {
      return this;
    }
  }

  private static final class SearchLimitException extends RuntimeException {
    private static final long serialVersionUID = 1L;
  }

  /** The certificates of one search, which ends after too many lookups. */
  private static final class LimitedCertStore extends CertStore {
    LimitedCertStore(CertStore store) throws GeneralSecurityException {
      super(new LimitedSpi(store), store.getProvider(), store.getType(), store.getCertStoreParameters());
    }
  }

  private static final class LimitedSpi extends CertStoreSpi {
    private final CertStore store;
    private int lookups;

    LimitedSpi(CertStore store) throws GeneralSecurityException {
      super(null);
      this.store = store;
    }

    @Override
    public Collection<? extends Certificate> engineGetCertificates(CertSelector selector) throws CertStoreException {
      lookups += 1;
      if (lookups > MAX_ISSUER_LOOKUPS) throw new SearchLimitException();
      return store.getCertificates(selector);
    }

    @Override
    public Collection<? extends CRL> engineGetCRLs(CRLSelector selector) throws CertStoreException {
      return store.getCRLs(selector);
    }
  }

  /** Compares both ends of the chain byte by byte, whatever the library says (icpCertificate.R3). */
  private static boolean endsMatch(
      List<? extends Certificate> path, X509Certificate root, X509Certificate cert, Set<TrustAnchor> anchors)
      throws CertificateException {
    Certificate first = path.isEmpty() ? root : path.get(0); // the path is empty when the given certificate is a root
    if (!Arrays.equals(first.getEncoded(), cert.getEncoded())) return false;
    for (TrustAnchor anchor : anchors) {
      if (Arrays.equals(anchor.getTrustedCert().getEncoded(), root.getEncoded())) return true;
    }
    return false;
  }

  private static boolean matchesPurpose(List<String> purposes, Purpose purpose) {
    return switch (purpose) {
      case ANY -> true;
      case SIGNING -> purposes.contains("digitalSignature") || purposes.contains("contentCommitment");
      case CLIENT_AUTH -> purposes.contains("digitalSignature") && purposes.contains("clientAuth");
    };
  }

  /** The certificates that icpCertificate.R5 keeps out of signing. An extension that cannot be read counts as one. */
  private static boolean isCaOrWebsite(X509Certificate cert) {
    try {
      List<String> eku = cert.getExtendedKeyUsage();
      if (eku != null && eku.contains(OID_SERVER_AUTH)) return true;
      // getBasicConstraints() gives -1 for one it cannot read, the same as for a certificate that is not a CA.
      byte[] value = cert.getExtensionValue(OID_BASIC_CONSTRAINTS);
      if (value == null) return false;
      byte[] constraints = ASN1OctetString.getInstance(ASN1Primitive.fromByteArray(value)).getOctets();
      return BasicConstraints.getInstance(ASN1Primitive.fromByteArray(constraints)).isCA();
    } catch (Exception unreadable) {
      return true;
    }
  }

  private static List<String> extractPurposes(X509Certificate cert) {
    List<String> out = new ArrayList<>();
    boolean[] ku = cert.getKeyUsage();
    if (ku != null) {
      if (ku.length > 0 && ku[0]) out.add("digitalSignature");
      if (ku.length > 1 && ku[1]) out.add("contentCommitment");
    }
    try {
      List<String> eku = cert.getExtendedKeyUsage();
      if (eku != null && eku.contains(OID_CLIENT_AUTH)) out.add("clientAuth");
    } catch (Exception ignored) {
      // ignore
    }
    return out;
  }
}
