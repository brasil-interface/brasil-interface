package br.com.brasilinterface.crypto;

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
import java.util.Locale;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.bouncycastle.asn1.ASN1Encodable;
import org.bouncycastle.asn1.ASN1IA5String;
import org.bouncycastle.asn1.ASN1OctetString;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.ASN1PrintableString;
import org.bouncycastle.asn1.ASN1Sequence;
import org.bouncycastle.asn1.ASN1String;
import org.bouncycastle.asn1.ASN1TaggedObject;
import org.bouncycastle.asn1.ASN1ObjectIdentifier;
import org.bouncycastle.asn1.ASN1UTF8String;
import org.bouncycastle.asn1.BEROctetString;
import org.bouncycastle.asn1.x509.BasicConstraints;

public final class IcpCertificate {
  private static final String OID_SAN = "2.5.29.17";
  private static final String OID_ICP_CPF = "2.16.76.1.3.1";
  private static final String OID_ICP_CNPJ = "2.16.76.1.3.3";
  private static final String OID_ICP_CPF_RESP = "2.16.76.1.3.4";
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

  /**
   * icpCertificate.R2: only spaces are dropped around a value, and the eight characters before the CPF are printable
   * ASCII, so another character in front never shifts the digits.
   */
  private static final Pattern CPF_VALUE = Pattern.compile("^ *[\\x21-\\x7e][\\x20-\\x7e]{7}([0-9]{11})");
  private static final Pattern CNPJ_VALUE = Pattern.compile("^ *([0-9A-Za-z]{12}[0-9]{2}) *\\z");

  public enum Purpose { ANY, SIGNING, CLIENT_AUTH }

  public record Options(List<String> intermediatesPem, List<String> rootsPem, String now, Purpose purpose) {
    public Options {
      intermediatesPem = texts(intermediatesPem, "intermediatesPem");
      rootsPem = texts(rootsPem, "rootsPem");
      purpose = purpose == null ? Purpose.ANY : purpose;
    }

    private static List<String> texts(List<String> given, String field) {
      if (given == null) return List.of();
      if (given.stream().anyMatch(Objects::isNull)) {
        throw new BrasilInterfaceCryptoException(
            BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "null in a list of PEM texts",
            "C-OPT-2",
            field);
      }
      return List.copyOf(given);
    }
  }

  public record Info(
      String kind,
      String cpf,
      String cnpj,
      String subject,
      String issuer,
      String serialNumber,
      String validFrom,
      String validUntil,
      List<String> purposes,
      boolean chainValid,
      String revocation,
      String status,
      String failureReason
  ) {}

  private IcpCertificate() {}

  public static Info inspect(String certPem, Options options) {
    Options opts = options == null ? new Options(List.of(), List.of(), null, Purpose.ANY) : options;
    Instant checkTime = parseNow(opts.now());
    if (opts.intermediatesPem().size() > MAX_INTERMEDIATES
        || opts.intermediatesPem().stream().mapToLong(String::length).sum() > MAX_INTERMEDIATES_CHARS) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
          "icpCertificate.inspect",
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
          "icpCertificate.inspect",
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

  /** Reads every field that is returned. The result of the chain is filled in later. */
  private static Info readInfo(X509Certificate cert) {
    String[] holder = extractIcpHolder(cert);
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

  private static Instant parseNow(String now) {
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
          "icpCertificate.inspect",
          "now must be YYYY-MM-DD",
          "C-SIG-10",
          "now");
    }
  }

  /** Reads the first PEM block of a text. */
  private static X509Certificate readPem(String pem) throws CertificateException {
    int start = pem == null || pem.length() > MAX_PEM_CHARS ? -1 : pem.indexOf("-----BEGIN ");
    int end = start < 0 ? -1 : pem.indexOf(PEM_END, start);
    if (end < 0 || !pem.startsWith(PEM_BEGIN, start) || pem.lastIndexOf("-----BEGIN ", end) != start) {
      throw new CertificateException("no PEM certificate");
    }
    byte[] block = pem.substring(start, end + PEM_END.length()).getBytes(StandardCharsets.UTF_8);
    return (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(new ByteArrayInputStream(block));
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

  private static String[] extractIcpHolder(X509Certificate cert) {
    String cpf = null;
    String cpfResp = null;
    String cnpj = null;
    byte[] extVal = cert.getExtensionValue(OID_SAN);
    if (extVal != null) {
      try {
        ASN1OctetString oct = ASN1OctetString.getInstance(ASN1Primitive.fromByteArray(extVal));
        ASN1Sequence seq = ASN1Sequence.getInstance(ASN1Primitive.fromByteArray(oct.getOctets()));
        for (int i = 0; i < seq.size(); i++) {
          String[] name = otherName(seq.getObjectAt(i));
          Matcher cpfMatch = CPF_VALUE.matcher(name[1]);
          Matcher cnpjMatch = CNPJ_VALUE.matcher(name[1]);
          if (OID_ICP_CPF.equals(name[0]) && cpfMatch.find()) cpf = cpfMatch.group(1);
          else if (OID_ICP_CPF_RESP.equals(name[0]) && cpfMatch.find()) cpfResp = cpfMatch.group(1);
          else if (OID_ICP_CNPJ.equals(name[0]) && cnpjMatch.find()) cnpj = cnpjMatch.group(1).toUpperCase(Locale.ROOT);
        }
      } catch (Exception malformed) {
        return new String[] {"other", null, null};
      }
    }
    if (cpf == null) cpf = cpfResp;
    if (cnpj != null) return new String[] {"eCNPJ", cpf, cnpj};
    if (cpf != null) return new String[] {"eCPF", cpf, null};
    return new String[] {"other", null, null};
  }

  /** The OID and the value of an otherName, which is "" for a type icpCertificate.R2 does not allow. */
  private static String[] otherName(ASN1Encodable generalName) {
    try {
      ASN1TaggedObject tagged = ASN1TaggedObject.getInstance(generalName);
      if (tagged.getTagNo() != 0) return new String[] {"", ""};
      ASN1Sequence name = ASN1Sequence.getInstance(tagged, false);
      String oid = ASN1ObjectIdentifier.getInstance(name.getObjectAt(0)).getId();
      ASN1Primitive value = ASN1TaggedObject.getInstance(name.getObjectAt(1)).getBaseObject().toASN1Primitive();
      if (value instanceof ASN1OctetString octets && !(value instanceof BEROctetString)) {
        return new String[] {oid, new String(octets.getOctets(), StandardCharsets.ISO_8859_1)};
      }
      boolean allowed = value instanceof ASN1PrintableString || value instanceof ASN1UTF8String || value instanceof ASN1IA5String;
      return new String[] {oid, allowed ? ((ASN1String) value).getString() : ""};
    } catch (RuntimeException malformed) {
      return new String[] {"", ""}; // it does not hide the other names
    }
  }
}
