// Copyright (c) 2026 Christian Flessa. All rights reserved.
// This file is licensed under the MIT license. See LICENSE in the project root for more information.
namespace Chaos.RepoBaseline.Tests;

using FluentAssertions;
using NUnit.Framework;

public class SdkPinTests
{
    private const String Template = """
                                    {
                                      "sdk": {
                                        "version": "10.0.100",
                                        "rollForward": "latestFeature",
                                        "allowPrerelease": false
                                      }
                                    }

                                    """;

    [Test]
    public void Adjust_PinsFirstSdkOfNewerFramework()
    {
        var (text, note) = SdkPin.Adjust(Template, ["net11.0"]);

        text.Should().Be(Template.Replace("10.0.100", "11.0.100", StringComparison.Ordinal));
        note.Should().Be("SDK 11.0.100 for net11.0");
    }

    [TestCase("net9.0", "net11.0", "net10.0")]
    [TestCase("net11.0", "net10.0", "net9.0")]
    [TestCase("net10.0", "net9.0", "net11.0")]
    public void Adjust_HighestFrameworkDecidesRegardlessOfOrder(String first, String second, String third)
    {
        var (text, note) = SdkPin.Adjust(Template, [first, second, third]);

        text.Should().Contain("\"version\": \"11.0.100\"");
        note.Should().Be("SDK 11.0.100 for net11.0");
    }

    [Test]
    public void Adjust_UsesMajorOnlyForNewerMinorOfSameMajor()
    {
        var (text, note) = SdkPin.Adjust(Template, ["net11.0", "net12.1"]);

        text.Should().Contain("\"version\": \"12.0.100\"");
        note.Should().Be("SDK 12.0.100 for net12.1");
    }

    [TestCase("net10.0")]
    [TestCase("net10.9")]
    [TestCase("net9.0")]
    [TestCase("net8.0")]
    public void Adjust_KeepsTemplateForFrameworkNotNewerThanSdkMajor(String framework)
    {
        var (text, note) = SdkPin.Adjust(Template, [framework]);

        text.Should().Be(Template);
        note.Should().BeNull();
    }

    [Test]
    public void Adjust_KeepsTemplateWhenAllFrameworksAreOlder()
    {
        var (text, note) = SdkPin.Adjust(Template, ["net10.0", "net9.0"]);

        text.Should().Be(Template);
        note.Should().BeNull();
    }

    [Test]
    public void Adjust_HandlesDoubleDigitMajors()
    {
        var (text, note) = SdkPin.Adjust(Template.Replace("10.0.100", "9.0.300", StringComparison.Ordinal), ["net10.0"]);

        text.Should().Contain("\"version\": \"10.0.100\"");
        note.Should().Be("SDK 10.0.100 for net10.0");

        var (newer, newerNote) = SdkPin.Adjust(Template, ["net12.0", "net9.0"]);

        newer.Should().Contain("\"version\": \"12.0.100\"");
        newerNote.Should().Be("SDK 12.0.100 for net12.0");

        // 9 < 10 numerically, although "9" sorts after "10" as text.
        var (older, olderNote) = SdkPin.Adjust(Template, ["net9.0"]);

        older.Should().Be(Template);
        olderNote.Should().BeNull();
    }

    [Test]
    public void Adjust_ComparesWithDoubleDigitSdkMajor()
    {
        var template = Template.Replace("10.0.100", "10.0.404", StringComparison.Ordinal);

        SdkPin.Adjust(template, ["net9.0"]).Text.Should().Be(template);
        SdkPin.Adjust(template, ["net10.0"]).Text.Should().Be(template);
        SdkPin.Adjust(template, ["net11.0"]).Text.Should().Contain("\"version\": \"11.0.100\"");
    }

    [TestCase("""{ "sdk": { "rollForward": "latestFeature" } }""", TestName = "Adjust_UnreadableTemplate_MissingVersion")]
    [TestCase("""{ "sdk": { "version": 10 } }""", TestName = "Adjust_UnreadableTemplate_VersionNotAString")]
    [TestCase("""{ "sdk": { "version": "latest" } }""", TestName = "Adjust_UnreadableTemplate_VersionWithoutNumbers")]
    [TestCase("""{ "sdk": { "version": "10.0" } }""", TestName = "Adjust_UnreadableTemplate_VersionWithoutPatch")]
    [TestCase("""{ "sdk": { "version": "v10.0.100" } }""", TestName = "Adjust_UnreadableTemplate_VersionWithPrefix")]
    [TestCase("""{ "sdk": "10.0.100" }""", TestName = "Adjust_UnreadableTemplate_SdkNotAnObject")]
    [TestCase("""{ "version": "10.0.100" }""", TestName = "Adjust_UnreadableTemplate_VersionOutsideSdk")]
    [TestCase("""{ "tools": { "sdk": { "version": "10.0.100" } } }""", TestName = "Adjust_UnreadableTemplate_SdkNotInRoot")]
    [TestCase("""["sdk"]""", TestName = "Adjust_UnreadableTemplate_RootNotAnObject")]
    [TestCase("""{ "sdk": { "version": "10.0.100" """, TestName = "Adjust_UnreadableTemplate_Truncated")]
    [TestCase("""{ "sdk": { "version": "\uD800" } }""", TestName = "Adjust_UnreadableTemplate_VersionWithUnpairedSurrogate")]
    [TestCase("""{ "sdk": { "version": "10.0.100\uD800" } }""", TestName = "Adjust_UnreadableTemplate_VersionWithTrailingUnpairedSurrogate")]
    [TestCase("""{ "sdk": { "version": "10.0.100", } }""", TestName = "Adjust_UnreadableTemplate_TrailingComma")]
    [TestCase("""{ "sdk": { "version": "10.0.100" } } // pin""", TestName = "Adjust_UnreadableTemplate_LineCommentAfterDocument")]
    [TestCase("{ // pin\n\"sdk\": { \"version\": \"10.0.100\" } }", TestName = "Adjust_UnreadableTemplate_LineComment")]
    [TestCase("""{ /* pin */ "sdk": { "version": "10.0.100" } }""", TestName = "Adjust_UnreadableTemplate_BlockComment")]
    [TestCase("""{ "sdk": { "version": "10.0.100" } } x""", TestName = "Adjust_UnreadableTemplate_TrailingGarbage")]
    [TestCase("not json", TestName = "Adjust_UnreadableTemplate_NotJson")]
    [TestCase("", TestName = "Adjust_UnreadableTemplate_Empty")]
    public void Adjust_KeepsUnreadableTemplate(String template)
    {
        var (text, note) = SdkPin.Adjust(template, ["net11.0"]);

        text.Should().Be(template);
        note.Should().BeNull();
    }

    [TestCase("""{ "\uD800": 1, "sdk": { "version": "10.0.100" } }""")]
    [TestCase("""{ "sdk": { "\uDC00": 2, "version": "10.0.100" } }""")]
    [TestCase("""{ "sdk": { "\uDC00": 2, "\u0076ersion": "10.0.100" } }""")]
    public void Adjust_ReplacesVersionNextToUndecodablePropertyNames(String template)
    {
        var (text, note) = SdkPin.Adjust(template, ["net11.0"]);

        text.Should().Be(template.Replace("10.0.100", "11.0.100", StringComparison.Ordinal));
        note.Should().Be("SDK 11.0.100 for net11.0");
    }

    [Test]
    public void Adjust_ReplacesOnlyTheVersionValue()
    {
        const String template = "{\n\t\"msbuild-sdks\": { \"Contoso.Sdk\": \"10.0.100\" },\n"
                                + "\t\"sdk\":   {\"rollForward\": \"latestFeature\",   \"version\" :  \"10.0.100\",\n"
                                + "\t\t\"allowPrerelease\": false\n\t},\n\t\"note\": \"10.0.100\"\n}";

        var (text, note) = SdkPin.Adjust(template, ["net11.0"]);

        text.Should().Be(template.Replace("\"version\" :  \"10.0.100\"", "\"version\" :  \"11.0.100\"", StringComparison.Ordinal));
        note.Should().Be("SDK 11.0.100 for net11.0");
    }

    [Test]
    public void Adjust_ReplacesVersionAfterNestedValuesAndUnicode()
    {
        const String template = "{\"other\": {\"sdk\": {\"version\": \"10.0.100\"}, \"list\": [1, {\"version\": \"10.0.100\"}]}, \"name\": \"ünï\","
                                + " \"sdk\": {\"nested\": {\"version\": \"10.0.100\"}, \"version\": \"10.0.100\"}}";

        var (text, _) = SdkPin.Adjust(template, ["net11.0"]);

        text.Should().Be("{\"other\": {\"sdk\": {\"version\": \"10.0.100\"}, \"list\": [1, {\"version\": \"10.0.100\"}]}, \"name\": \"ünï\","
                         + " \"sdk\": {\"nested\": {\"version\": \"10.0.100\"}, \"version\": \"11.0.100\"}}");
    }

    [Test]
    public void Adjust_KeepsLineEndingsAndMissingFinalNewline()
    {
        var template = Template.TrimEnd('\n').Replace("\n", "\r\n", StringComparison.Ordinal);

        var (text, _) = SdkPin.Adjust(template, ["net11.0"]);

        text.Should().Be(template.Replace("10.0.100", "11.0.100", StringComparison.Ordinal));
    }

    [Test]
    public void Adjust_ReplacesVersionWithSuffix()
    {
        var template = Template.Replace("10.0.100", "10.0.100-rc.1.25451.107", StringComparison.Ordinal);

        SdkPin.Adjust(template, ["net11.0"]).Text.Should().Be(Template.Replace("10.0.100", "11.0.100", StringComparison.Ordinal));
    }

    [Test]
    public void Adjust_KeepsTemplateWithoutFrameworks()
    {
        SdkPin.Adjust(Template, []).Should().Be((Template, (String?)null));
    }
}
