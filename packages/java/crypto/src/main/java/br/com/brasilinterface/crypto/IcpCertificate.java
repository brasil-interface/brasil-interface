package br.com.brasilinterface.crypto;

import java.util.List;

public final class IcpCertificate {
  static final String FUNCTION = "icpCertificate.inspect";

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
    return OwnStack.call(FUNCTION, () -> IcpCertificateCheck.inspect(certPem, options));
  }
}
