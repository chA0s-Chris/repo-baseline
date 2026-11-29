# Pin an SDK in `init` that can build the target frameworks

## Rationale

The `global.json` template of the `dotnet` profile pins SDK `10.0.100`. `init --target-frameworks net11.0` copies it unchanged, so the new repository selects SDK 10 and its first build fails with `NETSDK1045: The current .NET SDK does not support targeting .NET 11.0`. `init` reports success, and the `new-repository` skill finds the problem only in its final Release build. The maintainer had to edit `global.json` by hand. See [issue #49](https://github.com/chA0s-Chris/repo-baseline/issues/49).

`init` should write an SDK version that can build the highest requested target framework, so the generated repository builds without a manual fix, provided a compatible stable SDK is installed. Lower or equal target frameworks keep the pin of the template, which Renovate maintains.

## Acceptance Criteria

- [x] `init --target-frameworks net11.0` writes a `global.json` whose `sdk.version` is `11.0.100` when the template pins an SDK 10 version; `rollForward` (`latestFeature`) and `allowPrerelease` (`false`) are unchanged.
- [x] With several target frameworks, the highest one decides, regardless of their order in the option: `net9.0;net11.0;net10.0` pins `11.0.100`.
- [x] When the highest target framework is not newer than the SDK major of the template, the `global.json` is written byte for byte as the normal rendering of the template (BOM stripped and line endings normalized as for every template): `net10.0`, `net10.0;net9.0` and `net8.0` keep the template's version.
- [x] A template `global.json` whose `sdk.version` cannot be read (missing, not a string, not starting with `<major>.<minor>.<patch>`) or that is not valid JSON is written as its normal rendering, and `init` does not fail because of it. The existing errors for a template that is not valid UTF-8 or has an unfilled placeholder are unchanged.
- [x] `init` names the adjustment in its output, so that the user sees that the pin differs from the template, for example in the description of the `global.json` entry of the written-files list.
- [x] The adjustment applies only to the created-once `global.json` template of `init`. `sync` and `check` behave as before and report no finding for a repository whose `global.json` was adjusted or edited: the net11 case of `tests/tool/run.sh` runs `check` and `sync` after `init` and expects status 0 and no finding.
- [x] Unit tests in `tests/RepoBaseline.Tests/` cover the decision: a newer target framework, several frameworks in any order, an equal or older framework, a double-digit major, an unreadable template, and a template whose formatting and other properties (including an unrelated property that contains the old SDK version) stay as they are, with only the `sdk.version` value replaced.
- [x] `tests/tool/run.sh` has two cases that run `init` with the built tool against the real profiles of the working tree. The `net11.0` case uses a copy of the real profiles whose `profiles/dotnet/templates/global.json` is seeded with a known SDK 10 pin (`10.0.100`), asserts the written `sdk.version` `11.0.100` and the adjustment note in the output, and runs `check` and `sync` on the result expecting status 0. The `net10.0;net9.0` case uses the unmodified real profiles and asserts that the written `global.json` is identical to `profiles/dotnet/templates/global.json`.
- [x] `docs/design.md` (placeholders and `init` section) and `docs/layout-dotnet.md` (the `global.json` row) describe the adjustment, and the two documents stay consistent.
- [x] `dotnet test RepoBaseline.slnx -p:TreatWarningsAsErrors=true` and `bash tests/tool/run.sh` pass.

## Technical Details

**Decision: the tool adjusts the version; the template stays literal.** The issue allows either adjusting the pin or refusing or warning. The tool adjusts, because it gives a building repository with no manual step. Two alternatives were rejected:

- A `{{SdkVersion}}` placeholder in `profiles/dotnet/templates/global.json`. The literal version is what Renovate updates in this repository (`nuget` manager on `profiles/*/templates/**`; see `docs/design.md`, "Renovate preset"), as with the other template versions, and a placeholder would stop these updates. It would also need a new minimum tool version in `tool/minimum-tool-version`, because older tools reject an unknown placeholder.
- Refusing or warning only. The user would still have to fix the file, and the skill's checks would not change.

Because the template is unchanged, no profile release and no `tool/minimum-tool-version` change are needed, and the fix works with every existing profile release whose `global.json` pins a full SDK version.

**Where.** `InitCommand.RenderTemplates` fills every template through `Templates.Fill`. After filling the template at the target path `global.json`, it passes the text and `options.TargetFrameworks` to a new internal static helper (new component, for example `SdkPin` in its own file in `src/RepoBaseline/`). The helper is a pure function that returns the text and, when it changed it, a note for the output. `InitOptions.ByVersionDescending` already orders the monikers from the highest to the lowest version, and `FrameworkPattern` guarantees the form `net<major>.<minor>`; reuse them instead of parsing monikers again.

**Contract.** Let *T* be the major of the highest target framework and *S* the major of `sdk.version` in the template. When *T* > *S*, replace the version with `<T>.0.100`; the first feature band of a major is the lowest SDK that supports its target framework, and `latestFeature` rolls forward to later bands. Otherwise, or when *S* cannot be read, return the text unchanged. Compare the major only: a newer minor of the same major needs no new SDK. Change only the version value inside the existing text, so that the formatting, the line endings and the other properties of the template stay as they are; do not re-serialize the JSON. The helper reads `sdk.version` with `System.Text.Json` and treats invalid JSON as unreadable. It applies to the template at the path `global.json` only, whichever profile provides it, so a later profile can still replace the template.

**Output.** `RenderedTemplate` has no description today, and `Plan.Add` writes "created" or "overwritten". The output note should reach the written-files line of `global.json`, for example `global.json: created, SDK 11.0.100 for net11.0`, through the existing `PendingWrite` description. The implementer chooses how to carry the note, within the contract of the acceptance criterion and without changing the lines of other files.

**Tests.** The fixture in `tests/tool/run.sh` (`build_init_baseline`) has no `global.json` template, and many cases compare its full file list, so do not add one there. Use the real-profiles baseline instead, as the existing "real profiles" cases do. Renovate updates the literal pin of `profiles/dotnet/templates/global.json`, so no assertion may depend on its current value. The lower-target case compares the written file with the template file itself (for example with `cmp`). The `net11.0` case needs a known older pin, so it runs against a second fixture repository (new, for example `PINNED_BASELINE`) that is a copy of the real profiles committed with `global.json` seeded to `10.0.100`; the real-profiles fixture stays untouched. Both fixtures are built in the same way as `REAL_BASELINE`. The unit tests call the helper directly (the test project has `InternalsVisibleTo` access). No SDK 11 is needed for any test: the tests check the written file, not a build, and `init` neither discovers SDKs nor validates that a requested target framework exists. The tests use the unpacked tool, as every `init` case of the suite does; the packed tool compiles the same `InitCommand` code and the existing packed-tool smoke test (restore, `sync`, `check`) stays as it is, so no packed `init` case is added.

**Other repository files.**

- `docs/design.md` and `docs/layout-dotnet.md` say what the `global.json` pin is today ("`version` is a full SDK version") and what `init` does with it. No decision in `docs/decisions.md` covers the SDK pin, so none needs a status change; the implementer records the rule in the two documents only. `src/RepoBaseline/README.md` needs a change only if it lists what `init` writes.
- The `new-repository` skill reads the layout guide and the tool's output of the release it uses, and its step 6 already checks "the SDK that the generated `global.json` selects". It needs no change, so `plugins/repo-baseline/.claude-plugin/plugin.json` keeps its version.

PR/MR description must include:

- That the fix reaches users with the next tool release only; it needs no profile release and no change to `tool/minimum-tool-version`, because the `global.json` template is unchanged.
- That existing repositories are not affected: `global.json` is created once, and `sync` and `check` ignore it.
- That the alternative to refuse or warn from the issue was not chosen, with the reason from this plan.

Operational follow-up (outside this branch): the maintainer starts the "Release tool" workflow for a new tool version when the fix should be available through `dnx`. The release is a maintainer action, and the plan sets no date.
