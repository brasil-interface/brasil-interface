using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The bill types camara.listBills refuses, and the rule a 404 names (camara.R3, R8).</summary>
public class CamaraRequestTests
{
    private const string Bills = "camara.listBills";

    private static Task BadType(string? billType, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Bills, "billType", "camara.R3", http => Camara.ListBillsAsync(billType, 2023, 1, null, http), kind);

    [Fact]
    public async Task ABadBillTypeNamesItsField()
    {
        await BadType(null, ApiErrorKind.InvalidInput);
        await BadType("PL\uD800", ApiErrorKind.InvalidInput);
        await BadType("PL".PadRight(257));
        await BadType("");
        await BadType("P1");
        await BadType("ABCDEFGHIJK");
    }

    [Fact]
    public async Task AListThatIsNotFoundNamesTheErrorRule()
    {
        await Refused.NotFoundAsync("camara.listDeputies", "camara.R8", http => Camara.ListDeputiesAsync("RR", null, http));
        await Refused.NotFoundAsync(Bills, "camara.R8", http => Camara.ListBillsAsync("PL", 2023, 1, null, http));
    }
}
