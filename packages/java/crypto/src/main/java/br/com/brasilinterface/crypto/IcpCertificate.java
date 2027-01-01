package br.com.brasilinterface.crypto;

import java.util.List;
import java.util.Objects;

public final class IcpCertificate {
  static final String FUNCTION = "icpCertificate.inspect";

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
            FUNCTION,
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
    return OwnStack.call(FUNCTION, () -> IcpCertificateCheck.inspect(certPem, options));
  }
}
