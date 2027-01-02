# .NET Repository Layout

This guide describes the standard layout of a .NET repository that uses the `dotnet` profile. It serves two purposes: to keep existing repositories consistent, and to let an agent or a person create a new repository that matches the others.

Each entry states how it is maintained:

- **synced**: written and checked by the `repo-baseline` tool; never edit it in the repository (see [design.md](design.md)).
- **block**: the file contains synced managed blocks and local content.
- **created once**: created from a template by `init`; the repository owns it afterwards.
- **described**: created by hand following this guide.

Decisions referenced as `CS-…`, `BLD-…` and so on are recorded in [decisions.md](decisions.md).

## Overview

```
<repository>/
├── .agent-work/                  ignored
├── .github/                      GitHub only
│   ├── copilot-instructions.md   block
│   └── workflows/                described
├── .fallout/
│   └── parameters.json           described (only with a Fallout build/)
├── .nuke/
│   └── parameters.json           described (only with a NUKE build/)
├── .repo-baseline/               synced
│   ├── Common.props
│   ├── Packaging.props           dotnet-nuget only
│   ├── ReSharper.DotSettings
│   └── Tests.props
├── ai-plans/
│   └── AGENTS.md                 synced
├── artifacts/                    ignored
├── benchmarks/                   optional
│   ├── AGENTS.md                 described
│   └── Directory.Build.props     described
├── build/                        optional, described
├── dist/                         optional
├── docs/                         optional
├── src/
│   ├── Aspire/                   optional: app host and service defaults
│   ├── AGENTS.md                 created once
│   └── Directory.Build.props     created once
├── tests/
│   ├── Aspire/                   optional: end-to-end tests
│   ├── AGENTS.md                 created once
│   └── Directory.Build.props     created once
├── tmp/                          ignored
├── .editorconfig                 block
├── .gitignore                    block
├── .repo-baseline.json           created once
├── <Name>.slnx                   created once
├── <Name>.slnx.DotSettings       created once
├── <Name>.snk                    ignored, dotnet-nuget only
├── AGENTS.md                     block
├── CLAUDE.md                     synced
├── CODESTYLE.md                  block
├── Directory.Build.props         created once
├── Directory.Packages.props      created once
├── LICENSE                       public repositories
├── README.md                     created once
├── cleanup_code.sh               synced
├── coverlet.xml                  created once
├── dotnet-tools.json             created once (SDK 10+; older SDKs: .config/)
├── global.json                   created once
├── inspect_code.sh               synced
├── nuget.config                  created once
└── renovate.json                 created once
```

When the repository has a `build/` project, the bootstrap scripts are added to the root: `build.sh`, `build.cmd` and `build.ps1` for NUKE, `build.sh` and `build.ps1` for Fallout.

## Root Files

### Code style

| File | Kind | Notes |
|---|---|---|
| `.editorconfig` | block | The shared block comes first and starts with `root = true`. Local sections follow it: at least a `[*.cs]` section with the `file_header_template`, plus path-specific sections if needed. |
| `<Name>.slnx.DotSettings` | created once | Injects `.repo-baseline/ReSharper.DotSettings` as a settings layer. Contains only local settings: dictionary words and naming abbreviations (CS-3). Must not redefine shared keys. |
| `CODESTYLE.md` | block | Human-readable code style. The shared block comes first. Code style rules that apply to the whole repository follow it in the section `Repository-Specific Rules`, not in `AGENTS.md`; a rule that replaces a shared rule names it. Rules for one subtree only, such as `tests/`, may go into a nested `AGENTS.md` there (CS-15). |
| `cleanup_code.sh` | synced | Applies the `Zorn` cleanup profile to changed, staged and untracked files, or with `--all` to all files of the same types in the solution. Both modes leave Razor and plain XML files out (TOOL-1). |
| `inspect_code.sh` | synced | Runs ReSharper inspections on changed files, on a branch (`--base`), or on the whole solution (`--all`). Its warnings and errors are what needs fixing; suggestions are ignored (CS-11). Suppressed inspection IDs come from `.repo-baseline.json`, so the script needs `jq`. |
| `dotnet-tools.json` | created once | In the root for SDK 10 or later, in `.config/dotnet-tools.json` for older SDKs (BLD-5). Contains at least `chaos.repobaseline`, the tool of this baseline, `jetbrains.resharper.globaltools` and `dotnet-coverage`. A repository with a Fallout build also pins `fallout.globaltool` in it. Repositories add further tools such as `dotnet-ef`. |

### Agent instructions

| File | Kind | Notes |
|---|---|---|
| `AGENTS.md` | block | Local: project description, project structure, local development commands, and pointers to nested `AGENTS.md` files. Synced blocks: implementation rules, issue records (AGT-4), code style and inspections, and notes from agents (AGT-1). |
| `CLAUDE.md` | synced | Only points to `AGENTS.md`. |
| `ai-plans/AGENTS.md` | synced | Rules for Guided Coding plans and plan deviation files. |
| `.github/copilot-instructions.md` | block | The shared block lists directories that code reviews ignore. Repository-specific review hints follow it. |

The root `AGENTS.md` keeps a table of local development commands with at least these rows, adapted to the solution name:

| Purpose | Command |
|---|---|
| Restore local tools | `dotnet tool restore` |
| Apply the code style | `./cleanup_code.sh` |
| Inspect changed C# files | `./inspect_code.sh` |
| Inspect C# changes relative to a base | `./inspect_code.sh --base <revision>` |
| Complete test suite | `dotnet test <Name>.slnx` |
| Tests excluding integration and end-to-end tests | `dotnet test <Name>.slnx --filter "TestCategory!=Integration&TestCategory!=E2E"` |
| Release build | `dotnet build -c Release <Name>.slnx` |

### Build and packages

| File | Kind | Notes |
|---|---|---|
| `<Name>.slnx` | created once | The solution uses the XML format (`.slnx`). `init` creates it without projects; add every project in `src/`, `tests/`, `benchmarks/` and `build/` with `dotnet sln <Name>.slnx add --include-references false`. |
| `Directory.Build.props` | created once | Imports `.repo-baseline/Common.props`, then defines the target frameworks (see below) and local overrides. |
| `Directory.Packages.props` | created once | Enables Central Package Management (`ManagePackageVersionsCentrally`) and contains a `PackageVersion` for every referenced package, including those referenced by synced `.props` files. Projects reference packages without versions. |
| `global.json` | created once | Pins the SDK: `version` is a full SDK version, `rollForward` is `latestFeature`, `allowPrerelease` is `false`. Renovate updates it. When the highest target framework is newer than the SDK of the template, `init` pins `<major>.0.100` of that framework instead, such as `11.0.100` for `net11.0`, and names this in its output. |
| `nuget.config` | created once | Public repositories use only nuget.org (BLD-3). |
| `coverlet.xml` | created once | Run settings for the XPlat Code Coverage collector. The template includes all assemblies (`[*]*`) and excludes test assemblies (`[*.Tests]*`), generated files and members marked with `GeneratedCodeAttribute`, `CompilerGeneratedAttribute` or `ExcludeFromCodeCoverageAttribute`. |
| `renovate.json` | created once | Extends the shared preset (`github>chA0s-Chris/repo-baseline//renovate/default`) and adds local rules only. |
| `<Name>.snk` | ignored | Only for published libraries. Never committed; the release pipeline restores it from a CI secret (BLD-4). |

#### Target frameworks

A repository that targets a single framework sets `TargetFramework` in the root `Directory.Build.props`.

A library that targets several frameworks defines the list once and reuses it:

```xml
<PropertyGroup>
  <LatestTarget>net10.0</LatestTarget>
  <MainTargets>$(LatestTarget);net9.0;net8.0</MainTargets>
  <TargetFrameworks>$(MainTargets)</TargetFrameworks>
</PropertyGroup>
```

Projects that should not be multi-targeted, such as benchmarks or tools, use `$(LatestTarget)`.

### Repository metadata

| File | Kind | Notes |
|---|---|---|
| `.repo-baseline.json` | created once | Baseline version, profiles and the few settings shared scripts read ([design.md](design.md)). |
| `README.md` | created once | Description, installation or usage, and badges for public repositories. |
| `LICENSE` | created once | MIT for public repositories. |
| `CHANGELOG.md` | described | For published libraries, if the release process does not generate release notes elsewhere. |

## Directories

### `src/`

Contains the production projects, one directory per project, named after the project (`<Name>`, `<Name>.<Feature>`).

- **`src/Directory.Build.props`** (created once) imports the root `Directory.Build.props` and sets `GenerateDocumentationFile` to `true`. It appends `$(AdditionalConstants)` to `DefineConstants`, so the build pipeline can set constants such as `NUGET_RELEASE`. Published libraries also import `.repo-baseline/Packaging.props` and set package metadata: project URL, tags, copyright, and the package icon from `dist/`. Source Link comes from the .NET SDK; a repository on a self-hosted GitLab instance adds a `SourceLinkGitLabHost` item for its host here (BLD-6).
- **`src/Aspire/`** (optional) contains `MyProject.AppHost` and `MyProject.ServiceDefaults` for applications that use Aspire for local development and end-to-end tests (TST-5). In repositories that publish packages, `src/Aspire/Directory.Build.props` imports the parent file and sets `IsPackable` to `false`, so the pipeline does not pack the Aspire projects.
- **`src/AGENTS.md`** (created once) gives an overview of the projects (one bullet per project with its responsibility) and the production code rules specific to the repository.

### `tests/`

Contains one test project per production project, named `<ProjectUnderTest>.Tests`, plus the end-to-end test project if there is one.

- **`tests/Directory.Build.props`** (created once) imports the root `Directory.Build.props` and `.repo-baseline/Tests.props`, which provides the shared test packages (TST-1) and marks the projects as non-packable test projects. Local additions include `NoWarn` entries such as `CS0618;NU1701` and packages only this repository needs.
- **`tests/AGENTS.md`** (created once) contains the testing rules. A shared version is deferred (TST-2).
- **Structure** (TST-4): folders and namespaces mirror the production project. For `src/MyProject/Some/Feature/MyClass.cs`:
  - unit tests: `tests/MyProject.Tests/Some/Feature/MyClassTests.cs`
  - component tests for Razor and Blazor components, written with bUnit: `tests/MyProject.Tests/Some/Feature/MyClassComponentTests.cs`
  - integration tests: `tests/MyProject.Tests/Integration/Some/Feature/MyClassIntegrationTests.cs`
- **Shared integration setup**: an NUnit `[SetUpFixture]` in the `MyProject.Tests.Integration` namespace starts shared infrastructure such as Testcontainers once for all integration tests, and never for unit or component tests (TST-4).
- **End-to-end tests** (TST-5) live in `tests/Aspire/MyProject.E2E.Tests` and start the application through the Aspire app host.
- **Categories** (TST-3): component tests carry `[Category("Component")]`, integration tests `[Category("Integration")]` and end-to-end tests `[Category("E2E")]`. Unit tests carry no category. The fast-tests filter in the commands table excludes only `Integration` and `E2E`, so it still runs component tests.

### `benchmarks/`

Optional. Contains BenchmarkDotNet projects.

- **`benchmarks/Directory.Build.props`** imports the root file. In a repository with several target frameworks, it replaces multi-targeting with a single target: `<TargetFrameworks></TargetFrameworks>` and `<TargetFramework>$(LatestTarget)</TargetFramework>`. In a repository with one target framework, it keeps the root `TargetFramework`, because the root file defines no `LatestTarget` there. It sets `IsPackable` to `false`, so the pipeline does not pack the benchmarks.
- **`benchmarks/AGENTS.md`** contains the benchmark rules.
- `BenchmarkDotNet.Artifacts/` is ignored.

### `build/`

Optional. Contains the build project that defines the CI/CD pipeline and additional tooling. Repositories use either [NUKE](https://nuke.build/) or its successor [Fallout](https://fallout.build/). The profiles support both while any repository still uses NUKE. A repository uses one of them, not both.

- NUKE: `build/Nuke.csproj` is an executable project with `NukeRootDirectory` and `NukeScriptDirectory` set to `..`, `IsPackable` and `IsPublishable` set to `false`.
- Fallout: the build project is an executable project with `FalloutRootDirectory` and `FalloutScriptDirectory` set to `..`, `IsPackable` and `IsPublishable` set to `false`. Fallout creates it as `build/_build.csproj` by default; a repository may name it differently.
- `build/Directory.Build.props` and `build/Directory.Build.targets` deliberately do **not** import the parent files, so the root properties (warnings as errors, target frameworks) do not apply to the pipeline.
- The pipeline is a partial class `BuildPipeline`, split by concern: `BuildPipeline.cs` (parameters and entry point), `BuildPipeline.Common.cs`, `BuildPipeline.Build.cs`, `BuildPipeline.Test.cs`, `BuildPipeline.Tools.cs`, and depending on the project type `BuildPipeline.NuGet.cs` (packing and publishing packages) or `BuildPipeline.Publish.cs` (publishing applications).
- The `Test` target runs every test project with the XPlat Code Coverage collector and `coverlet.xml` and writes the merged report to `artifacts/test-coverage/coverage.cobertura.merged.xml`.
- NUKE: `.nuke/parameters.json` names the solution; `.nuke/` is otherwise ignored.
- Fallout: `.fallout/parameters.json` holds the build parameters, such as the solution; `.fallout/` is otherwise ignored, including the generated `.fallout/build.schema.json`.
- NUKE: `build.sh`, `build.cmd` and `build.ps1` at the root bootstrap the pipeline.
- Fallout: `build.sh` and `build.ps1` at the root bootstrap the pipeline. They run `dotnet tool restore` and then `dotnet fallout`, so the local tool manifest must pin `fallout.globaltool`. A repository that wants a `build.cmd` provides its own.
- Use `bash ./build.sh <Target>` with either tool.

The pipeline code is repository-specific and not synced.

### `ai-plans/`

Contains Guided Coding plans and plan deviation files, named after the issue number (`0042-short-description.md`). The rules are in the synced `ai-plans/AGENTS.md`.

### `docs/`, `dist/`

Optional. `docs/` contains user and architecture documentation. `dist/` contains distribution assets such as the package icon.

### Ignored directories

- `artifacts/` holds build output, packages and coverage reports.
- `tmp/` is for temporary files of any kind, for people and agents alike.
- `.agent-work/` gives access to the private issue records, see below.

All three are in the shared `.gitignore` block. `.idea/` is ignored in the local part, which `init` creates (TOOL-4).

### Issue records

Workflows that work on an issue can keep private records, so that the next contributor knows what happened, where work stopped and why decisions were made. The `issue-records` block in `AGENTS.md` contains the rules for agents (AGT-4); this section describes the same rules. Records are created only as needed, and every issue has one history with up to two files:

- `decisions.md`: significant choices with their rationale and consequences. Explicit human requirements are kept apart from engineering choices.
- `work-log.md`: timestamped milestones by workflow phase, including checks, pauses, decisions and resumptions, without session transcripts or secrets.

| Storage | Place of the histories | Entry in `.agent-work/` |
|---|---|---|
| Repository-wide (default) | `agent-work/` in the common Git directory, which `git rev-parse --path-format=absolute --git-common-dir` prints. All linked worktrees share it. | symbolic link to the history |
| Checkout-local | `.agent-work/` at the root of the checkout | real directory with the files |
| Central (optional) | a configured root directory with a separate directory per repository | symbolic link to the history |

With the default storage, the checkout view of the records for the plan `0123-example.md` looks like this:

```
.agent-work/
└── 0123-example/                 link to the history
    ├── decisions.md
    └── work-log.md
```

- **Identity**: a history belongs to a repository and an issue, including host and project where needed. Both files record these identities, and workflows verify them before they resume work or curate material for publication. They look for a history with the same identities before they create one, so a changed issue title or a frozen plan never starts another. The plan name without extension and freeze timestamp is only a readable label.
- **Checkout entries**: `.agent-work/` is a real directory, because the ignore pattern does not match a symbolic link at the root. It has one entry per issue worked on in that checkout. Workflows create links only when this is authorized and supported, verify that the paths are ignored and untracked, and verify the target of an existing link before they reuse it. For a link, they check the entry itself, because Git does not look behind it. Existing records and unrelated links are preserved.
- **Direct links**: private progress reports and handoffs link the files directly. When symbolic links are not supported or the name of an entry is taken, these direct links are the only access.
- **Limits**: on resume, the records are checked against the current requirements, plan and implementation. They never grant permission, and the rules for unrelated observations and follow-up issues still apply. Records and their private details stay out of version control and published descriptions. The maintainer decides on retention, deletion and archiving.

The `repo-baseline` tool only provides the ignore rule and the block. It needs no placeholder, creates no links, and never creates, reads, publishes or removes records; that is up to the workflows.

## Creating a New Repository

Required inputs:

| Input | `init` option | Example |
|---|---|---|
| Name (solution and root namespace) | `--name` | `Chaos.Example` |
| Project type | `--type` | `application` or `library` (published library) |
| Forge, including the repository URL | `--forge`, `--repository-url` | `github` and `https://github.com/chA0s-Chris/Chaos.Example` |
| Target frameworks | `--target-frameworks` | `net10.0`, or a list such as `'net10.0;net9.0'` for libraries |
| Visibility | `--private` for a private repository | public by default |
| Optional parts | none; added by hand | `build/`, `benchmarks/`, `docs/`, Aspire (`src/Aspire/`, `tests/Aspire/`) |

Steps:

1. Run `init` with `dnx Chaos.RepoBaseline@<tool-version>`, these inputs and the `repo-baseline` version (see the README). It selects the profiles `common`, `dotnet`, `dotnet-nuget` for published libraries, and `github` or `gitlab`. It writes all synced and created-once files, including an empty `<Name>.slnx`, generates the strong-name key for libraries, and adds `.idea/` and the key's file name to the local part of `.gitignore`. A private repository gets no `LICENSE`, and its file header does not mention the MIT license.
2. Create the projects in `src/` and `tests/` and add them to the existing `<Name>.slnx` with `dotnet sln <Name>.slnx add --include-references false`.
3. Fill in the local parts: project description and structure in `AGENTS.md`, the project overview in `src/AGENTS.md`, package metadata in `src/Directory.Build.props`, and the package versions in `Directory.Packages.props`.
4. Add `build/` and the CI workflow if needed. For published libraries, store the Base64-encoded strong-name key as a CI secret.
5. Run `git init` unless the directory already is the root of a Git repository, then `dotnet tool restore`, `dotnet restore <Name>.slnx`, `./cleanup_code.sh`, `dotnet build -c Release <Name>.slnx`, `dotnet test <Name>.slnx` and the `check` command. `cleanup_code.sh` selects files through Git and can rewrite source and project files, so it needs the repository and runs before the build and the tests. All must succeed before the first commit.

The `new-repository` agent skill of this repository's Claude Code plugin follows steps 1–3 and 5 and lists step 4 as manual steps; see the README.
