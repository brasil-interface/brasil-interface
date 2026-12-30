using Xunit;

namespace BrasilInterface.Tests;

/// <summary>nfeRejection: the table lookup, the wording of a code, and the null and over-long values.</summary>
public class NfeRejectionTests
{
    [Theory]
    [InlineData("100")]
    [InlineData("204")]
    [InlineData("301")]
    [InlineData("1000")]
    [InlineData("1368")]
    [InlineData(" 204 ")]
    [InlineData("2 04")]
    [InlineData("1 000")]
    public void IsValidAcceptsTheCodesOfTheTable(string value) => Assert.True(NfeRejection.IsValid(value));

    [Theory]
    [InlineData("000")]
    [InlineData("20")]
    [InlineData("2040")]
    [InlineData("20400")]
    [InlineData("20A")]
    [InlineData("")]
    [InlineData("２０４")]
    public void IsValidIsFalseForAnyKeyOutsideTheTable(string value) => Assert.False(NfeRejection.IsValid(value));

    [Fact]
    public void IsValidIsFalseForANullOrAnOverLongValue()
    {
        Assert.False(NfeRejection.IsValid(null));
        Assert.False(NfeRejection.IsValid(new string('2', 257)));
    }

    [Fact]
    public void GetReturnsTheRecordOfACode()
    {
        Assert.Equal(
            new NfeRejectionInfo("100", "processing", "Autorizado o uso da NF-e", null),
            NfeRejection.Get("100"));
        Assert.Equal(
            new NfeRejectionInfo(
                "204",
                "rejected",
                "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
                "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente."),
            NfeRejection.Get(" 204 "));
        Assert.Equal(
            new NfeRejectionInfo(
                "301",
                "denied",
                "Uso Denegado: Irregularidade fiscal do emitente",
                "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas."),
            NfeRejection.Get("301"));
        Assert.Equal(
            new NfeRejectionInfo(
                "1000",
                "rejected",
                "Município do fato gerador do IBS informado indevidamente",
                null),
            NfeRejection.Get("1000"));
        Assert.Equal(
            new NfeRejectionInfo(
                "1368",
                "rejected",
                "Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
                null),
            NfeRejection.Get("1368"));
    }

    [Fact]
    public void GetGivesNullForAnUnknownOrMalformedKeyAndNull()
    {
        Assert.Null(NfeRejection.Get("000"));
        Assert.Null(NfeRejection.Get("20A"));
        Assert.Null(NfeRejection.Get(""));
        Assert.Null(NfeRejection.Get(null));
    }
}
