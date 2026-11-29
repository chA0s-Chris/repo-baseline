// Copyright (c) 2026 Christian Flessa. All rights reserved.
// This file is licensed under the MIT license. See LICENSE in the project root for more information.
namespace Chaos.RepoBaseline;

using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

/// <summary>
/// Raises the SDK version of a created-once <c>global.json</c> template when a target framework needs a newer SDK.
/// </summary>
internal static class SdkPin
{
    /// <summary>
    /// The target path of the template that <see cref="Adjust"/> applies to.
    /// </summary>
    public const String TemplatePath = "global.json";

    private static readonly Regex SdkVersion = new(@"^(?<major>[0-9]{1,9})\.[0-9]+\.[0-9]+");

    private static readonly Byte[] SdkName = "sdk"u8.ToArray();
    private static readonly Byte[] VersionName = "version"u8.ToArray();

    /// <summary>
    /// When the highest of <paramref name="targetFrameworks"/> has a higher major version than <c>sdk.version</c> in
    /// <paramref name="text"/>, replaces that value with the first SDK of the major version of the framework, which is the lowest
    /// SDK that can build it. The pin may then roll forward to later feature bands. Only the version value is replaced; the
    /// rest of the text stays as it is. Only strict JSON is read: text that is not valid JSON, such as text with comments or a trailing
    /// comma, and text without a readable <c>sdk.version</c> is returned unchanged.
    /// </summary>
    /// <returns>The text, and a note for the output when the text was changed.</returns>
    public static (String Text, String? Note) Adjust(String text, IReadOnlyList<String> targetFrameworks)
    {
        var highest = InitOptions.ByVersionDescending(targetFrameworks).FirstOrDefault();
        if ((highest is null) || !TryReadMajor(highest, out var frameworkMajor))
        {
            return (text, null);
        }

        var content = Encoding.UTF8.GetBytes(text);
        if (!TryFindVersion(content, out var start, out var end, out var current))
        {
            return (text, null);
        }

        var match = SdkVersion.Match(current);
        if (!match.Success || !Int32.TryParse(match.Groups["major"].Value, NumberStyles.None, CultureInfo.InvariantCulture, out var sdkMajor) || (frameworkMajor <= sdkMajor))
        {
            return (text, null);
        }

        var version = $"{frameworkMajor.ToString(CultureInfo.InvariantCulture)}.0.100";
        Byte[] replaced = [..content[..start], ..Encoding.UTF8.GetBytes($"\"{version}\""), ..content[end..]];
        var adjusted = Encoding.UTF8.GetString(replaced);
        return (adjusted, $"SDK {version} for {highest}");
    }

    private static Boolean TryReadMajor(String framework, out Int32 major)
    {
        // The moniker has the form net<major>.<minor>, which InitOptions validates.
        var dot = framework.IndexOf('.', StringComparison.Ordinal);
        major = 0;
        return framework.StartsWith("net", StringComparison.Ordinal) && (dot > 3)
                                                                     && Int32.TryParse(framework.AsSpan(3, dot - 3), NumberStyles.None, CultureInfo.InvariantCulture, out major);
    }

    /// <summary>
    /// Compares the current property name with <paramref name="expected"/> without creating a string. A name that cannot be decoded,
    /// such as one with an unpaired surrogate escape, is a name of some other property.
    /// </summary>
    private static Boolean NameIs(ref Utf8JsonReader reader, Byte[] expected)
    {
        try
        {
            return reader.ValueTextEquals(expected);
        }
        catch (InvalidOperationException)
        {
            return false;
        }
    }

    /// <summary>
    /// Finds the string value of <c>sdk.version</c> and the byte range of its token, including the quotes.
    /// </summary>
    private static Boolean TryFindVersion(Byte[] content, out Int32 start, out Int32 end, out String version)
    {
        start = end = 0;
        version = String.Empty;
        try
        {
            // The reader stops at the version; a complete parse also rejects a document that is invalid after it.
            using var document = JsonDocument.Parse(content);
            var reader = new Utf8JsonReader(content);
            if (!reader.Read() || (reader.TokenType != JsonTokenType.StartObject))
            {
                return false;
            }

            // Depth 1 holds the properties of the root object, depth 2 those of "sdk".
            var inSdk = false;
            while (reader.Read())
            {
                if (reader.TokenType == JsonTokenType.PropertyName)
                {
                                        if ((reader.CurrentDepth == 1) && NameIs(ref reader, SdkName))
                    {
                        if (!reader.Read())
                        {
                            return false;
                        }

                        inSdk = reader.TokenType == JsonTokenType.StartObject;
                        if (!inSdk)
                        {
                            reader.TrySkip();
                        }
                    }
                    else if (inSdk && (reader.CurrentDepth == 2) && NameIs(ref reader, VersionName))
                    {
                        if (!reader.Read() || (reader.TokenType != JsonTokenType.String))
                        {
                            return false;
                        }

                        start = (Int32)reader.TokenStartIndex;
                        end = (Int32)reader.BytesConsumed;
                        version = reader.GetString() ?? String.Empty;
                        return true;
                    }
                    else
                    {
                        // A value that is an object or array is skipped; a scalar needs no skipping.
                        if (!reader.Read())
                        {
                            return false;
                        }

                        reader.TrySkip();
                    }
                }
                else if (reader.TokenType == JsonTokenType.EndObject)
                {
                    if (reader.CurrentDepth == 1)
                    {
                        inSdk = false;
                    }
                }
            }
        }
        catch (JsonException)
        {
            // Invalid JSON is unreadable, so the template stays as it is.
        }
        catch (InvalidOperationException)
        {
            // A string that is valid JSON but cannot be decoded, such as an unpaired surrogate escape, is unreadable too.
        }

        return false;
    }
}
