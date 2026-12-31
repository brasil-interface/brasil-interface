using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The checks of a JSON body before it is parsed (DEC-800, DEC-801).</summary>
public sealed class JsonLimitsTests
{
    private static readonly (string Body, bool Readable)[] Bodies =
    [
        (Repeat("[", 100) + Repeat("]", 100), true),
        (Repeat("[", 101) + Repeat("]", 101), false),
        (Repeat("{\"a\":", 101) + "1" + Repeat("}", 101), false),
        ("[" + Repeat("[],", 101) + "1]", true),
        ("[\"" + Repeat("[", 101) + "\"]", true),
        ("[\"\\\"" + Repeat("[", 101) + "\\\\\"]", true),
        ("[" + Repeat("9", 10000) + "]", true),
        ("[" + Repeat("9", 10001) + "]", false),
        (Repeat("9", 10001), false),
        ("[\"" + Repeat("9", 10001) + "\"]", true),
        ("[\"" + Repeat("9", 10001) + "\"," + Repeat("9", 10001) + "]", false),
        ("[" + Repeat("9", 10001) + ",\"a\"]", false),
        ("[\"\\ud83d\\uDE00\"]", true),
        ("[\"\\\\ud800\"]", true),
        ("[\"\\uD7ff\"]", true),
        ("[\"\\ud800\"]", false),
        ("[\"\\uDC00\"]", false),
        ("[\"\\ude00\\ud83d\"]", false),
        ("[\"\\ud83dx\"]", false),
        ("[\"\\uD83D\\u0041\"]", false),
        ("[\"\\n\\ud83d\\ud83d\"]", false),
        ("\"abc", true),
        ("\"abc\\", true),
        ("", true),
    ];

    [Fact]
    public void ABodyHasAtMost100LevelsShortNumbersAndWholeSurrogatePairs() =>
        Assert.All(Bodies, item => Assert.Equal(item.Readable, JsonLimits.Readable(item.Body)));

    [Fact]
    public void ABodyOf100LevelsIsReadAndADeeperOneIsNot()
    {
        Assert.NotNull(Http.JsonOf(Repeat("[", 100) + Repeat("]", 100)));
        Assert.Null(Http.JsonOf(Repeat("[", 101) + Repeat("]", 101)));
    }

    private static string Repeat(string text, int count) => string.Concat(Enumerable.Repeat(text, count));
}
