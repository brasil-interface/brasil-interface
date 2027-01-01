using Xunit;

namespace BrasilInterface.Tests;

/// <summary>What an error carries (C-ERR-3): the kind, the function, the field and the rule.</summary>
internal static class Refused
{
    /// <summary>A call that raises invalid_argument and names the field and the rule.</summary>
    internal static void Argument(string function, string field, string rule, Action call)
    {
        BrasilInterfaceException error = Assert.Throws<BrasilInterfaceException>(call);
        Assert.Equal((ErrorKind.InvalidArgument, function, field, rule), (error.Kind, error.Function, error.Field, error.Rule));
    }
}
