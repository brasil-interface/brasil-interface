package br.com.brasilinterface.apis;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.security.AlgorithmParameters;
import java.security.GeneralSecurityException;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import javax.crypto.Cipher;
import javax.crypto.EncryptedPrivateKeyInfo;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/** An invented certificate and its key, both made in this run. None is ever saved. */
record Issued(String name, KeyPair keys, X509Certificate certificate) {
  private static final int SEQUENCE = 0x30;
  private static final int OCTETS = 0x04;
  private static final byte[] TRUE = {0x01, 0x01, (byte) 0xff};
  private static final AtomicInteger SERIAL = new AtomicInteger();
  private static final DateTimeFormatter TIME =
      DateTimeFormatter.ofPattern("yyMMddHHmmss'Z'").withZone(ZoneOffset.UTC);
  private static final byte[] CA =
      der(SEQUENCE, oid("551d13"), TRUE, der(OCTETS, der(SEQUENCE, TRUE)));

  /** A pair of keys: EC with a curve, or RSA with a number of bits. */
  static KeyPair keysOf(String algorithm, int bits) {
    try {
      KeyPairGenerator generator = KeyPairGenerator.getInstance(algorithm);
      generator.initialize(bits);
      return generator.generateKeyPair();
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  /** An authority with its own signature. */
  static Issued root(String name) {
    KeyPair keys = keysOf("EC", 256);
    return signed(name, keys, name, keys, CA);
  }

  /** An authority under this one. */
  Issued authority(String other) {
    return signed(other, keysOf("EC", 256), name, keys, CA);
  }

  /** The certificate of a company under this one. */
  Issued company(String other, KeyPair own) {
    return signed(other, own, name, keys, new byte[0]);
  }

  /** The certificate of a server at an address, under this one. */
  Issued server(int... address) {
    byte[] host = new byte[address.length];
    for (int i = 0; i < host.length; i++) {
      host[i] = (byte) address[i];
    }
    byte[] names = der(SEQUENCE, oid("551d11"), der(OCTETS, der(SEQUENCE, der(0x87, host))));
    return signed("Invented Server", keysOf("EC", 256), name, keys, names);
  }

  private static Issued signed(
      String name, KeyPair own, String issuer, KeyPair issuerKeys, byte[] extension) {
    byte[] algorithm = der(SEQUENCE, oid("2a8648ce3d040302"));
    Instant now = Instant.now();
    byte[] content =
        der(
            SEQUENCE,
            der(0xa0, der(0x02, new byte[] {2})),
            der(0x02, BigInteger.valueOf(SERIAL.incrementAndGet()).toByteArray()),
            algorithm,
            named(issuer),
            der(SEQUENCE, time(now.minus(Duration.ofDays(1))), time(now.plus(Duration.ofDays(1)))),
            named(name),
            own.getPublic().getEncoded(),
            extension.length == 0 ? extension : der(0xa3, der(SEQUENCE, extension)));
    try {
      Signature signer = Signature.getInstance("SHA256withECDSA");
      signer.initSign(issuerKeys.getPrivate());
      signer.update(content);
      byte[] whole = der(SEQUENCE, content, algorithm, der(0x03, new byte[] {0}, signer.sign()));
      return new Issued(
          name,
          own,
          (X509Certificate)
              CertificateFactory.getInstance("X.509")
                  .generateCertificate(new ByteArrayInputStream(whole)));
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  /** One DER value: tag, length and content. */
  private static byte[] der(int tag, byte[]... parts) {
    ByteArrayOutputStream content = new ByteArrayOutputStream();
    List.of(parts).forEach(content::writeBytes);
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    out.write(tag);
    if (content.size() >= 256) {
      out.write(0x82);
      out.write(content.size() >> 8);
    } else if (content.size() >= 128) {
      out.write(0x81);
    }
    out.write(content.size());
    out.writeBytes(content.toByteArray());
    return out.toByteArray();
  }

  private static byte[] oid(String hex) {
    return der(0x06, HexFormat.of().parseHex(hex));
  }

  private static byte[] time(Instant at) {
    return der(0x17, TIME.format(at).getBytes(StandardCharsets.US_ASCII));
  }

  private static byte[] named(String name) {
    byte[] text = der(0x0c, name.getBytes(StandardCharsets.UTF_8));
    return der(SEQUENCE, der(0x31, der(SEQUENCE, oid("550403"), text)));
  }

  static String pem(String label, byte[] content) {
    return "-----BEGIN "
        + label
        + "-----\n"
        + Base64.getMimeEncoder(64, new byte[] {'\n'}).encodeToString(content)
        + "\n-----END "
        + label
        + "-----\n";
  }

  String certificatePem() {
    try {
      return pem("CERTIFICATE", certificate.getEncoded());
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  /** The certificate with a change in the hex of its DER. */
  String damagedPem(String from, String to) {
    try {
      return pem("CERTIFICATE", changed(certificate.getEncoded(), from, to));
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  /** The key with a change in the hex of its DER. */
  String damagedKeyPem(String from, String to) {
    return pem("PRIVATE KEY", changed(keys.getPrivate().getEncoded(), from, to));
  }

  private static byte[] changed(byte[] der, String from, String to) {
    return HexFormat.of().parseHex(HexFormat.of().formatHex(der).replaceFirst(from, to));
  }

  String keyPem() {
    return pem("PRIVATE KEY", keys.getPrivate().getEncoded());
  }

  /** The key with a password. */
  String encryptedKeyPem() {
    String algorithm = "PBEWithHmacSHA256AndAES_256";
    try {
      Cipher cipher = Cipher.getInstance(algorithm);
      cipher.init(
          Cipher.ENCRYPT_MODE,
          SecretKeyFactory.getInstance(algorithm)
              .generateSecret(new PBEKeySpec("invented".toCharArray())));
      AlgorithmParameters parameters = cipher.getParameters();
      byte[] content = cipher.doFinal(keys.getPrivate().getEncoded());
      return pem(
          "ENCRYPTED PRIVATE KEY", new EncryptedPrivateKeyInfo(parameters, content).getEncoded());
    } catch (GeneralSecurityException | IOException e) {
      throw new IllegalStateException(e);
    }
  }
}
