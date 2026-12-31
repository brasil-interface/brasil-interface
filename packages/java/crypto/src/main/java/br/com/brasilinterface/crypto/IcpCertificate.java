package br.com.brasilinterface.crypto;

import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.security.cert.CertPathBuilder;
import java.security.cert.CertPathBuilderException;
import java.security.cert.CertStore;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.CollectionCertStoreParameters;
import java.security.cert.PKIXBuilderParameters;
import java.security.cert.PKIXCertPathBuilderResult;
import java.security.cert.TrustAnchor;
import java.security.cert.X509CertSelector;
import java.security.cert.X509Certificate;
import java.security.interfaces.RSAPublicKey;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.util.ArrayList;
import java.util.Date;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.bouncycastle.asn1.ASN1OctetString;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.ASN1Sequence;
import org.bouncycastle.asn1.ASN1String;
import org.bouncycastle.asn1.ASN1TaggedObject;
import org.bouncycastle.asn1.ASN1ObjectIdentifier;

public final class IcpCertificate {
  private static final String OID_SAN = "2.5.29.17";
  private static final String OID_ICP_CPF = "2.16.76.1.3.1";
  private static final String OID_ICP_CNPJ = "2.16.76.1.3.3";
  private static final String OID_ICP_CPF_RESP = "2.16.76.1.3.4";
  private static final String OID_CLIENT_AUTH = "1.3.6.1.5.5.7.3.2";
  private static final Set<String> WEAK_SIG_OIDS = Set.of(
      "1.2.840.113549.1.1.2",
      "1.2.840.113549.1.1.4",
      "1.2.840.113549.1.1.5",
      "1.2.840.10040.4.3",
      "1.2.840.10045.4.1"
  );

  /** icpCertificate.R3: the most CA certificates allowed between the certificate and the root. */
  private static final int MAX_CHAIN_CAS = 3;

  public enum Purpose { ANY, SIGNING, CLIENT_AUTH }

  public record Options(List<String> intermediatesPem, List<String> rootsPem, String now, Purpose purpose) {
    public Options {
      intermediatesPem = intermediatesPem == null ? List.of() : List.copyOf(intermediatesPem);
      rootsPem = rootsPem == null ? List.of() : List.copyOf(rootsPem);
      purpose = purpose == null ? Purpose.ANY : purpose;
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
    X509Certificate cert = parseCert(certPem);
    String[] holder = extractIcpHolder(cert);
    List<String> purposes = extractPurposes(cert);
    String failureReason = verifyChain(cert, opts.intermediatesPem(), opts.rootsPem(), checkTime, opts.purpose());
    boolean chainValid = failureReason == null;

    return new Info(
        holder[0],
        holder[1],
        holder[2],
        cert.getSubjectX500Principal().getName(),
        cert.getIssuerX500Principal().getName(),
        cert.getSerialNumber().toString(16),
        cert.getNotBefore().toInstant().atOffset(ZoneOffset.UTC).toLocalDate().toString(),
        cert.getNotAfter().toInstant().atOffset(ZoneOffset.UTC).toLocalDate().toString(),
        purposes,
        chainValid,
        "not_checked",
        chainValid ? "chain_ok_revocation_unchecked" : "invalid",
        failureReason
    );
  }

  private static Instant parseNow(String now) {
    if (now == null || now.isEmpty()) {
      return Instant.now();
    }
    try {
      DateTimeFormatter fmt = DateTimeFormatter.ofPattern("uuuu-MM-dd").withResolverStyle(ResolverStyle.STRICT);
      return LocalDate.parse(now, fmt).atStartOfDay(ZoneOffset.UTC).toInstant();
    } catch (DateTimeParseException ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_ARGUMENT,
          "icpCertificate.inspect",
          "now must be YYYY-MM-DD",
          "C-SIG-10",
          "now");
    }
  }

  private static X509Certificate parseCert(String pem) {
    if (pem == null || !pem.contains("BEGIN CERTIFICATE")) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT,
          "icpCertificate.inspect",
          "invalid PEM certificate",
          "icpCertificate.R1",
          null);
    }
    try {
      CertificateFactory cf = CertificateFactory.getInstance("X.509");
      return (X509Certificate) cf.generateCertificate(new ByteArrayInputStream(pem.getBytes(StandardCharsets.UTF_8)));
    } catch (CertificateException ex) {
      throw new BrasilInterfaceCryptoException(
          BrasilInterfaceCryptoException.ErrorKind.INVALID_INPUT,
          "icpCertificate.inspect",
          "invalid PEM certificate",
          "icpCertificate.R1",
          null);
    }
  }

  private static String verifyChain(
      X509Certificate cert, List<String> intermediatesPem, List<String> rootsPem, Instant now, Purpose purpose) {
    if (WEAK_SIG_OIDS.contains(cert.getSigAlgOID())) {
      return "weak_algorithm";
    }
    if (cert.getPublicKey() instanceof RSAPublicKey rsa && rsa.getModulus().bitLength() < 2048) {
      return "weak_algorithm";
    }
    if (!matchesPurpose(cert, purpose)) {
      return "wrong_purpose";
    }
    if (now.isBefore(cert.getNotBefore().toInstant())) {
      return "not_yet_valid";
    }
    if (now.isAfter(cert.getNotAfter().toInstant())) {
      return "expired";
    }

    try {
      List<String> rootList = rootsPem.isEmpty() ? IcpRoots.DEFAULT_PEM : rootsPem;
      Set<TrustAnchor> anchors = new HashSet<>();
      for (String r : rootList) {
        anchors.add(new TrustAnchor(parseCert(r), null));
      }
      List<X509Certificate> storeCerts = new ArrayList<>();
      storeCerts.add(cert);
      for (String im : intermediatesPem) {
        try {
          storeCerts.add(parseCert(im));
        } catch (BrasilInterfaceCryptoException ignored) {
          // Ignore unreadable extra intermediates
        }
      }
      X509CertSelector target = new X509CertSelector();
      target.setCertificate(cert);
      PKIXBuilderParameters params = new PKIXBuilderParameters(anchors, target);
      params.addCertStore(CertStore.getInstance("Collection", new CollectionCertStoreParameters(storeCerts)));
      params.setRevocationEnabled(false);
      params.setDate(Date.from(now));
      params.setMaxPathLength(MAX_CHAIN_CAS);
      PKIXCertPathBuilderResult res;
      try {
        res = (PKIXCertPathBuilderResult) CertPathBuilder.getInstance("PKIX").build(params);
      } catch (CertPathBuilderException ex) {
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
      for (var cObj : res.getCertPath().getCertificates()) {
        X509Certificate c = (X509Certificate) cObj;
        if (WEAK_SIG_OIDS.contains(c.getSigAlgOID())) return "weak_algorithm";
        if (c.getPublicKey() instanceof RSAPublicKey rsa && rsa.getModulus().bitLength() < 2048) {
          return "weak_algorithm";
        }
      }
      X509Certificate root = res.getTrustAnchor().getTrustedCert();
      if (root != null) {
        if (root.getPublicKey() instanceof RSAPublicKey rsa && rsa.getModulus().bitLength() < 2048) {
          return "weak_algorithm";
        }
        if (now.isAfter(root.getNotAfter().toInstant())) {
          return "expired";
        }
        if (now.isBefore(root.getNotBefore().toInstant())) {
          return "not_yet_valid";
        }
      }
      return null;
    } catch (CertPathBuilderException ex) {
      for (Throwable t = ex; t != null; t = t.getCause()) {
        String msg = t.getMessage() == null ? "" : t.getMessage().toLowerCase();
        if (msg.contains("expired") || msg.contains("timestamp") || msg.contains("notafter")) return "expired";
        if (msg.contains("notbefore") || msg.contains("not yet valid")) return "not_yet_valid";
      }
      String msg = ex.getMessage() == null ? "" : ex.getMessage().toLowerCase();
      if (msg.contains("trust anchor") || msg.contains("issuer") || msg.contains("unable to find valid certification path")) {
        return "unknown_root";
      }
      return "invalid_chain";
    } catch (Exception ex) {
      return "invalid_chain";
    }
  }

  private static boolean matchesPurpose(X509Certificate cert, Purpose purpose) {
    if (purpose == Purpose.ANY) return true;
    boolean[] ku = cert.getKeyUsage();
    if (ku == null) return false;
    if (purpose == Purpose.SIGNING) {
      return (ku.length > 0 && ku[0]) || (ku.length > 1 && ku[1]);
    }
    if (purpose == Purpose.CLIENT_AUTH) {
      if (!(ku.length > 0 && ku[0])) return false;
      try {
        List<String> eku = cert.getExtendedKeyUsage();
        return eku != null && eku.contains(OID_CLIENT_AUTH);
      } catch (Exception ex) {
        return false;
      }
    }
    return false;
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
          ASN1TaggedObject tagged = ASN1TaggedObject.getInstance(seq.getObjectAt(i));
          if (tagged.getTagNo() == 0) {
            ASN1Sequence on = ASN1Sequence.getInstance(tagged, false);
            String oid = ASN1ObjectIdentifier.getInstance(on.getObjectAt(0)).getId();
            ASN1TaggedObject valTag = ASN1TaggedObject.getInstance(on.getObjectAt(1));
            ASN1Primitive inner = valTag.getBaseObject().toASN1Primitive();
            String raw = inner instanceof ASN1OctetString os
                ? new String(os.getOctets(), StandardCharsets.UTF_8).trim()
                : inner instanceof ASN1String s ? s.getString().trim() : "";
            if ((OID_ICP_CPF.equals(oid) || OID_ICP_CPF_RESP.equals(oid)) && raw.length() >= 19) {
              String cand = raw.substring(8, 19);
              if (cand.matches("\\d{11}")) {
                if (OID_ICP_CPF.equals(oid)) cpf = cand;
                else cpfResp = cand;
              }
            } else if (OID_ICP_CNPJ.equals(oid)) {
              String up = raw.toUpperCase();
              if (up.matches("[0-9A-Z]{12}\\d{2}")) cnpj = up;
            }
          }
        }
      } catch (Exception ignored) {
        // ignore malformed SAN
      }
    }
    if (cpf == null) cpf = cpfResp;
    if (cnpj != null) return new String[] {"eCNPJ", cpf, cnpj};
    if (cpf != null) return new String[] {"eCPF", cpf, null};
    return new String[] {"other", null, null};
  }
}
