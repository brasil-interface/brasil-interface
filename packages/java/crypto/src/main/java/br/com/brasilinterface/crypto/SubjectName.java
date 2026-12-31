package br.com.brasilinterface.crypto;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import org.bouncycastle.asn1.ASN1Encoding;
import org.bouncycastle.asn1.ASN1IA5String;
import org.bouncycastle.asn1.ASN1Primitive;
import org.bouncycastle.asn1.ASN1PrintableString;
import org.bouncycastle.asn1.ASN1String;
import org.bouncycastle.asn1.ASN1UTF8String;
import org.bouncycastle.asn1.x500.AttributeTypeAndValue;
import org.bouncycastle.asn1.x500.RDN;
import org.bouncycastle.asn1.x500.X500Name;

/** Formats a certificate subject as cmsSign.R5 says. */
final class SubjectName {
  /** RFC 4514 section 3. Any other attribute is written as its dotted OID. */
  private static final Map<String, String> NAMES = Map.of(
      "2.5.4.3", "CN",
      "2.5.4.6", "C",
      "2.5.4.7", "L",
      "2.5.4.8", "ST",
      "2.5.4.9", "STREET",
      "2.5.4.10", "O",
      "2.5.4.11", "OU",
      "0.9.2342.19200300.100.1.1", "UID",
      "0.9.2342.19200300.100.1.25", "DC");

  private SubjectName() {}

  static String format(X500Name name) throws IOException {
    List<String> parts = new ArrayList<>();
    for (RDN rdn : name.getRDNs()) {
      List<String> attrs = new ArrayList<>();
      for (AttributeTypeAndValue attr : rdn.getTypesAndValues()) {
        attrs.add(formatAttribute(attr));
      }
      parts.add(String.join("+", attrs));
    }
    Collections.reverse(parts);
    return String.join(",", parts);
  }

  private static String formatAttribute(AttributeTypeAndValue attr) throws IOException {
    String oid = attr.getType().getId();
    String name = NAMES.get(oid);
    ASN1Primitive value = attr.getValue().toASN1Primitive();
    boolean text = value instanceof ASN1UTF8String
        || (value instanceof ASN1PrintableString || value instanceof ASN1IA5String)
            && ((ASN1String) value).getString().chars().allMatch(ch -> ch < 128);
    if (name != null && text) {
      return name + "=" + escape(((ASN1String) value).getString());
    }
    return (name == null ? oid : name) + "=#" + HexFormat.of().formatHex(value.getEncoded(ASN1Encoding.DER));
  }

  /** Escapes an attribute value per RFC 4514 section 2.4. */
  private static String escape(String value) {
    StringBuilder out = new StringBuilder();
    for (int i = 0; i < value.length(); i++) {
      char ch = value.charAt(i);
      if (ch == 0) {
        out.append("\\00");
        continue;
      }
      if ("\\,+\"<>;".indexOf(ch) >= 0
          || (i == 0 && (ch == ' ' || ch == '#'))
          || (i == value.length() - 1 && ch == ' ')) {
        out.append('\\');
      }
      out.append(ch);
    }
    return out.toString();
  }
}
