import br.com.brasilinterface.crypto.IcpCertificate;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

class Example {
  public static void main(String[] args) throws Exception {
    var options =
        new IcpCertificate.Options(
            List.of(Files.readString(Path.of("intermediate.pem"))),
            null, // the roots of ICP-Brasil
            null, // today
            IcpCertificate.Purpose.SIGNING);
    var info = IcpCertificate.inspect(Files.readString(Path.of("certificate.pem")), options);
    System.out.println(info.kind() + " " + info.status() + " " + info.failureReason());
  }
}
