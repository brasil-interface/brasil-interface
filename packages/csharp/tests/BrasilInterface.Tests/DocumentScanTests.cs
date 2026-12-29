using System.Diagnostics;
using Xunit;

namespace BrasilInterface.Tests;

/// <summary>documentScan: find and mask over a text, positions in code points, and the refusals of R1.</summary>
public class DocumentScanTests
{
    private const string Cpf = "17286809725";
    private const string Cnpj = "12.abc.345/01de-35";
    private const int Max = 1_000_000;

    private static void AssertR1(BrasilInterfaceException error, string function)
    {
        Assert.Equal(ErrorKind.InvalidInput, error.Kind);
        Assert.Equal(function, error.Function);
        Assert.Equal("documentScan.R1", error.Rule);
    }

    [Fact]
    public void FindsEachDocumentWithItsPositionInCodePoints()
    {
        var expected = new List<DocumentMatch>
        {
            new("cpf", Cpf, 2, 13),
            new("cnpj", "12ABC34501DE35", 16, 34),
        };
        Assert.Equal(expected, DocumentScan.Find($"😀 {Cpf}, 😀{Cnpj}"));
    }

    [Fact]
    public void MasksEachDocumentAndKeepsTheRest()
    {
        Assert.Equal("a ***.868.097-**\n**.***.***/****-** b", DocumentScan.Mask($"a {Cpf}\n{Cnpj} b"));
    }

    [Fact]
    public void MaskLeavesAMaskedTextAsItIs()
    {
        const string masked = "***.868.097-** **.***.***/****-**";
        Assert.Equal(masked, DocumentScan.Mask(masked));
    }

    [Fact]
    public void FindsNothingInAnEmptyOrPlainText()
    {
        Assert.Empty(DocumentScan.Find(""));
        Assert.Empty(DocumentScan.Find("sem documento aqui"));
        Assert.Equal("", DocumentScan.Mask(""));
    }

    [Fact]
    public void GoesOnFromTheNextPositionAfterARefusedCandidate()
    {
        Assert.Single(DocumentScan.Find($"172.868.097-26.{Cpf}"));
        Assert.Empty(DocumentScan.Find("00000000000000 111.111.111-11"));
    }

    [Fact]
    public void RefusesAllZeroNumbers()
    {
        Assert.Empty(DocumentScan.Find("00.000.000/0000-00"));
        Assert.Empty(DocumentScan.Find("00000000000"));
    }

    [Fact]
    public void RequiresTheWholeNumberAndTheMask()
    {
        Assert.Empty(DocumentScan.Find("172868097251"));
        Assert.Empty(DocumentScan.Find("172 868 097 25"));
        Assert.Equal(new DocumentMatch("cpf", Cpf, 7, 18), Assert.Single(DocumentScan.Find($"/users/{Cpf}/")));
    }

    // A lone surrogate cannot sit in an attribute argument (it is written as U+FFFD there), so the values are built here.
    [Fact]
    public void RefusesWhatIsNotTextWithR1()
    {
        foreach (string? value in new[] { null, "\uD800a" })
        {
            AssertR1(Assert.Throws<BrasilInterfaceException>(() => DocumentScan.Find(value)), "documentScan.find");
            AssertR1(Assert.Throws<BrasilInterfaceException>(() => DocumentScan.Mask(value)), "documentScan.mask");
        }
    }

    [Fact]
    public void TakesOneMillionCodePointsAndRefusesOneMore()
    {
        string tail = $" {Cpf}";
        string text = string.Concat(Enumerable.Repeat("😀", Max - tail.Length)) + tail;
        Assert.Equal(Max, Assert.Single(DocumentScan.Find(text)).End);
        AssertR1(Assert.Throws<BrasilInterfaceException>(() => DocumentScan.Find(text + " ")), "documentScan.find");
    }

    [Fact]
    public void AnswersFastOnTextFullOfNearMatches()
    {
        string text = string.Concat(Enumerable.Repeat("172.868.097-26.", 60_000));
        var watch = Stopwatch.StartNew();
        Assert.Empty(DocumentScan.Find(text));
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(5));
    }
}
