package br.com.brasilinterface.crypto;

import java.nio.charset.StandardCharsets;
import java.security.cert.X509Certificate;
import java.util.Locale;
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

/** Reads the CPF and the CNPJ of an ICP-Brasil certificate (icpCertificate.R2). */
final class IcpHolder {
  private static final String OID_SAN = "2.5.29.17";
  private static final String OID_ICP_CPF = "2.16.76.1.3.1";
  private static final String OID_ICP_CNPJ = "2.16.76.1.3.3";
  private static final String OID_ICP_CPF_RESP = "2.16.76.1.3.4";

  /**
   * icpCertificate.R2: only spaces are dropped around a value, and the eight characters before the CPF are printable
   * ASCII, so another character in front never shifts the digits.
   */
  private static final Pattern CPF_VALUE = Pattern.compile("^ *[\\x21-\\x7e][\\x20-\\x7e]{7}([0-9]{11})");
  private static final Pattern CNPJ_VALUE = Pattern.compile("^ *([0-9A-Za-z]{12}[0-9]{2}) *\\z");

  private IcpHolder() {}

  /** The kind, the CPF and the CNPJ. */
  static String[] read(X509Certificate cert) {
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
