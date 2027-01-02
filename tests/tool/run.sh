#!/bin/bash
# Tests for the tool: built once and started with `dotnet`, and once packed and installed as a .NET tool through a
# tool manifest, as in the README's CI snippet.
#
# The tests build a fixture repo-baseline repository under tmp/ with fixture profiles, tag releases in it, and run
# the tool with `--checkout` against throwaway target repositories. A second fixture repository has profiles with
# templates under the names that `init` selects. The fixture profiles are independent of the real ones, so profile
# changes do not break the tests. Release archives are packed from the fixture with tool/pack-profiles.sh into a
# cache directory set with REPO_BASELINE_CACHE, so no test downloads anything. The tests need bash, Git, GNU tar,
# gzip, sha256sum and the .NET 10 SDK or later.
set -euo pipefail

# Throwaway repositories must not depend on the user's or system's Git configuration,
# such as commit signing or hooks.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE=1

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${ROOT}/tmp/tool-tests"
BASELINE="${WORK}/baseline"
CACHE="${WORK}/cache"

# CI passes the tool package that it packed; see the test "packed tool".
if [ -n "${TOOL_PACKAGE_DIR:-}${TOOL_PACKAGE_VERSION:-}" ] && { [ -z "${TOOL_PACKAGE_DIR:-}" ] || [ -z "${TOOL_PACKAGE_VERSION:-}" ]; }; then
    echo "Set both TOOL_PACKAGE_DIR and TOOL_PACKAGE_VERSION, or neither." >&2
    exit 2
fi

rm -rf "${WORK}"
mkdir -p "${WORK}"

# Writes a file from its arguments, one line each, creating parent directories.
write() {
    local path="$1"
    shift
    mkdir -p "$(dirname "${path}")"
    printf '%s\n' "$@" > "${path}"
}

# The header of a synced whole file, as the real profiles write it; the fixture whole files do not use it.
WHOLE_FILE_HEADER='Managed by repo-baseline (https://example.invalid/repo-baseline). Do not edit; change it there.'

# Copies the script that packs release archives into a fixture checkout, with a minimum tool version that the
# tool under test, a development build with the version 0.0.0-dev, meets.
copy_packer() {
    mkdir -p "$1/tool"
    cp "${ROOT}/tool/pack-profiles.sh" "$1/tool/pack-profiles.sh"
    write "$1/tool/minimum-tool-version" '0.0.0-dev'
}

commit() {
    git -C "$1" add --all
    git -C "$1" commit --quiet -m "$2"
}

# The fixture repo-baseline repository:
#   base   whole files (one executable), an .editorconfig block and two AGENTS.md blocks at the end
#   extra  a second .editorconfig fragment and an AGENTS.md block at the start
#   net    the shared ReSharper settings and a .props file with package references
#   forge  a block in .github/review.md
# v1.0.0 and v1.1.0 differ in docs/GUIDE.md and the rules block; HEAD is an unreleased commit after v1.1.0.
build_baseline() {
    mkdir -p "${BASELINE}"
    git -C "${BASELINE}" init --quiet --initial-branch=main
    git -C "${BASELINE}" config user.email test@example.invalid
    git -C "${BASELINE}" config user.name test
    copy_packer "${BASELINE}"

    local profiles="${BASELINE}/profiles"
    write "${profiles}/base/profile.json" '{' '  "blocks": [' \
        '    { "id": "editorconfig", "file": ".editorconfig", "source": "blocks/editorconfig.editorconfig", "position": "start" },' \
        '    { "id": "rules", "file": "AGENTS.md", "source": "blocks/rules.md", "position": "end" },' \
        '    { "id": "notes", "file": "AGENTS.md", "source": "blocks/notes.md", "position": "end" }' \
        '  ]' '}'
    write "${profiles}/base/blocks/editorconfig.editorconfig" 'root = true' '' '[*]' 'indent_style = space'
    write "${profiles}/base/blocks/rules.md" '## Rules' '' 'Rules v1.'
    write "${profiles}/base/blocks/notes.md" '## Notes' '' 'Report notes.'
    write "${profiles}/base/files/tool.sh" '#!/bin/bash' 'echo tool'
    chmod +x "${profiles}/base/files/tool.sh"
    write "${profiles}/base/files/docs/GUIDE.md" 'Guide v1.'
    printf '\x89PNG\r\n\x1a\n\x00\xff\xfe' > "${profiles}/base/files/logo.png"

    write "${profiles}/extra/profile.json" '{' '  "blocks": [' \
        '    { "id": "editorconfig", "file": ".editorconfig", "source": "blocks/editorconfig.editorconfig", "position": "start" },' \
        '    { "id": "extra", "file": "AGENTS.md", "source": "blocks/extra.md", "position": "start" }' \
        '  ]' '}'
    write "${profiles}/extra/blocks/editorconfig.editorconfig" '[*.cs]' 'indent_size = 4'
    write "${profiles}/extra/blocks/extra.md" 'Extra rules.'

    write "${profiles}/net/profile.json" '{ "blocks": [] }'
    write "${profiles}/net/files/.repo-baseline/ReSharper.DotSettings" \
        '<!-- Managed by repo-baseline. -->' \
        '<wpf:ResourceDictionary xml:space="preserve" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:s="clr-namespace:System;assembly=mscorlib" xmlns:wpf="http://schemas.microsoft.com/winfx/2006/xaml/presentation">' \
        '  <s:Boolean x:Key="/Default/Shared/A/@EntryValue">True</s:Boolean>' \
        '  <s:String x:Key="/Default/Shared/B/@EntryValue">b</s:String>' \
        '  <s:String x:Key="/Default/Environment/InjectedLayers/FileInjectedLayer/=ABC/RelativePath/@EntryValue">shared</s:String>' \
        '</wpf:ResourceDictionary>'
    write "${profiles}/net/files/.repo-baseline/Tests.props" \
        '<Project>' '  <ItemGroup>' '    <PackageReference Include="NUnit" />' \
        '    <PackageReference Include="FluentAssertions" />' '  </ItemGroup>' '</Project>'

    write "${profiles}/forge/profile.json" '{' '  "blocks": [' \
        '    { "id": "review", "file": ".github/review.md", "source": "blocks/review.md", "position": "start" }' \
        '  ]' '}'
    write "${profiles}/forge/blocks/review.md" 'Review rules.'

    commit "${BASELINE}" v1.0.0
    git -C "${BASELINE}" tag v1.0.0

    write "${profiles}/base/files/docs/GUIDE.md" 'Guide v2.'
    write "${profiles}/base/blocks/rules.md" '## Rules' '' 'Rules v2.'
    commit "${BASELINE}" v1.1.0
    git -C "${BASELINE}" tag v1.1.0

    write "${profiles}/base/files/docs/GUIDE.md" 'Guide unreleased.'
    commit "${BASELINE}" unreleased

    # A release that needs a newer tool than the one under test.
    fixture_ref newer-tool write "${BASELINE}/tool/minimum-tool-version" '99.0.0'

    # Refs whose profiles are invalid, and one with a stray file under profiles/.
    fixture_ref broken broken_profile "${profiles}/broken"
    fixture_ref marker-fragment write "${profiles}/base/blocks/notes.md" '## Notes' '' '<!-- END repo-baseline: notes -->'
    fixture_ref overlap write "${profiles}/extra/files/.github/review.md" 'Review.'
    fixture_ref conflicting-position sed -i 's/"extra", "file": "AGENTS.md", "source": "blocks\/extra.md", "position": "start"/"rules", "file": "AGENTS.md", "source": "blocks\/extra.md", "position": "start"/' \
        "${profiles}/extra/profile.json"
    fixture_ref duplicate-block sed -i 's/"id": "notes"/"id": "rules"/' "${profiles}/base/profile.json"
    fixture_ref array-profile write "${profiles}/base/profile.json" '[]'
    fixture_ref profiles-readme write "${profiles}/README.md" 'Profiles.'
    fixture_ref path-collision write "${profiles}/extra/files/docs" 'A file where base needs a directory.'
    fixture_ref manifest-file write "${profiles}/base/files/.repo-baseline.json" '{}'
    fixture_ref fenced-fragment write "${profiles}/base/blocks/notes.md" '## Notes' '' '```markdown' \
        '<!-- BEGIN repo-baseline: example -->' '<!-- END repo-baseline: example -->' '```'
    fixture_ref backslash-path write "${profiles}/base/files/..\\outside.txt" 'Outside.'
    fixture_ref drive-file write "${profiles}/base/files/C:/outside.txt" 'Outside.'
    fixture_ref drive-block sed -i 's/"file": "AGENTS.md", "source": "blocks\/rules.md"/"file": "C:\/AGENTS.md", "source": "blocks\/rules.md"/' \
        "${profiles}/base/profile.json"
    fixture_ref case-collision write "${profiles}/extra/files/TOOL.sh" 'Echo.'
    fixture_ref case-parent write "${profiles}/extra/files/Docs" 'A file where base needs a directory.'
    fixture_ref case-unselected write "${profiles}/base/files/.github/Review.md" 'Review.'
    fixture_ref latin1-fragment latin1_file "${profiles}/base/blocks/notes.md"
    fixture_ref device-name write "${profiles}/base/files/docs/NUL.md" 'Device.'
    fixture_ref trailing-dot write "${profiles}/base/files/docs." 'Dot.'
    fixture_ref symlink-fragment symlink_file "${profiles}/base/blocks/notes.md" rules.md
    fixture_ref forbidden-character write "${profiles}/base/files/docs/a?.md" 'Question.'
    fixture_ref superscript-device write "${profiles}/base/files/docs/COM¹.md" 'Device.'
    fixture_ref dotdot-block sed -i 's/"file": "AGENTS.md", "source": "blocks\/rules.md"/"file": "..\/outside.md", "source": "blocks\/rules.md"/' \
        "${profiles}/base/profile.json"
    fixture_ref console-device write "${profiles}/base/files/docs/"'CONIN$.md' 'Console.'
    fixture_ref newline-id sed -i 's/"id": "rules"/"id": "rules\\n"/' "${profiles}/base/profile.json"
    fixture_ref normalization-collision normalization_pair "${profiles}"
    fixture_ref latin1-path latin1_file "${profiles}/base/files/docs/$(printf 'x\xe4').md"
    fixture_ref unclosed-fence write "${profiles}/base/blocks/notes.md" '## Notes' '' '```markdown'

    # docs/GUIDE.md as a synced whole file with the header, and as a block target with a start and an end block.
    fixture_ref guide-header write "${profiles}/base/files/docs/GUIDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Guide with header.'
    fixture_ref guide-block guide_block "${profiles}"
}

# Turns the whole file docs/GUIDE.md of the base profile into a block target.
guide_block() {
    rm "$1/base/files/docs/GUIDE.md"
    sed -i 's|^  "blocks": \[$|&\n    { "id": "guide", "file": "docs/GUIDE.md", "source": "blocks/guide.md", "position": "start" },\n    { "id": "guide-notes", "file": "docs/GUIDE.md", "source": "blocks/guide-notes.md", "position": "end" },|' \
        "$1/base/profile.json"
    write "$1/base/blocks/guide.md" '## Guide'
    write "$1/base/blocks/guide-notes.md" 'Guide notes.'
}

# A profile whose block targets a file type without a block marker syntax.
broken_profile() {
    write "$1/profile.json" '{' '  "blocks": [' \
        '    { "id": "notes", "file": "notes.txt", "source": "blocks/notes.txt", "position": "end" }' '  ]' '}'
    write "$1/blocks/notes.txt" 'Notes.'
}

# Replaces a file with a symbolic link to the given target.
symlink_file() {
    rm "$1"
    ln -s "$2" "$1"
}

# Writes the same file name in composed (base) and decomposed (extra) Unicode form.
normalization_pair() {
    write "$1/base/files/docs/$(printf '\xc3\xa9').md" 'Composed.'
    write "$1/extra/files/docs/$(printf 'e\xcc\x81').md" 'Decomposed.'
}

# Writes a file that is not valid UTF-8.
latin1_file() {
    printf 'Notes \xE4.\n' > "$1"
}

# Creates a ref from main whose only commit runs the given command in the fixture repository.
fixture_ref() {
    local name="$1"
    shift
    git -C "${BASELINE}" switch --quiet -c "${name}" main
    "$@"
    commit "${BASELINE}" "${name}"
    git -C "${BASELINE}" switch --quiet main
}

FAILURES=0
TESTS=0
TARGET=""

# Creates a target repository with a manifest for the given profiles (a JSON array) and version.
new_target() {
    TARGET="${WORK}/target-${TESTS}"
    mkdir -p "${TARGET}"
    git -C "${TARGET}" init --quiet
    write "${TARGET}/.repo-baseline.json" '{' "  \"version\": \"${2:-1.0.0}\"," "  \"profiles\": $1" '}'
}

# The tool is built once, so that MSBuild does not check it on every call, as `dotnet run` would.
TOOL="${WORK}/bin/Chaos.RepoBaseline.dll"

build_tool() {
    local build_log
    if ! build_log=$(dotnet build "${ROOT}/src/RepoBaseline/RepoBaseline.csproj" -o "${WORK}/bin" 2>&1); then
        echo "Building the tool failed:"
        echo "${build_log}"
        exit 1
    fi
}

# Runs the tool with the given repo-baseline checkout as --checkout, from inside that checkout, and records its exit
# code and combined output in STATUS and OUTPUT.
run_tool_from() {
    local checkout="$1"
    shift
    set +e
    OUTPUT=$(cd "${checkout}" && dotnet "${TOOL}" --checkout "${checkout}" "$@" 2>&1)
    STATUS=$?
    set -e
}

# Runs the tool without --checkout, so that it reads release archives from the cache.
run_tool_with_archives() {
    set +e
    OUTPUT=$(cd "${WORK}" && REPO_BASELINE_CACHE="${CACHE}" dotnet "${TOOL}" "$@" 2>&1)
    STATUS=$?
    set -e
}

# Packs the profiles of a ref of the fixture repository with its own tool/pack-profiles.sh as release <version>
# into the cache, as if the tool had downloaded and verified it.
pack_release() {
    local ref="$1" version="$2" clone="${WORK}/pack-$2"
    rm -rf "${clone}"
    git clone --quiet --branch "${ref}" "file://${BASELINE}" "${clone}" 2> /dev/null
    bash "${clone}/tool/pack-profiles.sh" "${version}" "${CACHE}/${version}" > /dev/null
}

run_tool() {
    run_tool_from "${BASELINE}" "$@"
}

fail() {
    echo "  FAIL: $1"
    echo "${OUTPUT}" | sed 's/^/    | /'
    FAILURES=$((FAILURES + 1))
}

expect_status() {
    [ "${STATUS}" -eq "$1" ] || fail "expected exit code $1, got ${STATUS}"
}

expect_output() {
    grep -qF -- "$1" <<< "${OUTPUT}" || fail "expected output to contain: $1"
}

expect_no_output() {
    if grep -qF -- "$1" <<< "${OUTPUT}"; then fail "expected output not to contain: $1"; fi
}

# Compares a target file with the given lines.
expect_file() {
    local path="${TARGET}/$1"
    shift
    if [ ! -f "${path}" ]; then
        fail "expected file $1"
    elif ! diff <(printf '%s\n' "$@") "${path}" > "${WORK}/diff" 2>&1; then
        OUTPUT=$(cat "${WORK}/diff")
        fail "unexpected content in ${path#"${TARGET}/"}"
    fi
}

expect_no_file() {
    [ ! -e "${TARGET}/$1" ] || fail "expected no file $1"
}

expect_executable() {
    [ -x "${TARGET}/$1" ] || fail "expected $1 to be executable"
}

test_case() {
    TESTS=$((TESTS + 1))
    echo "$1"
}

build_tool
build_baseline

test_case "sync: writes whole files and blocks into an empty repository"
new_target '["base", "extra"]'
run_tool sync "${TARGET}"
expect_status 0
expect_file tool.sh '#!/bin/bash' 'echo tool'
expect_executable tool.sh
expect_file docs/GUIDE.md 'Guide v1.'
cmp -s "${BASELINE}/profiles/base/files/logo.png" "${TARGET}/logo.png" || fail "expected logo.png to be written byte for byte"
expect_file .editorconfig '# BEGIN repo-baseline: editorconfig' 'root = true' '' '[*]' 'indent_style = space' '' \
    '[*.cs]' 'indent_size = 4' '# END repo-baseline: editorconfig'
expect_file AGENTS.md '<!-- BEGIN repo-baseline: extra -->' 'Extra rules.' '<!-- END repo-baseline: extra -->' '' \
    '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'
run_tool check "${TARGET}"
expect_status 0
expect_output "No findings"

test_case "sync: replaces block content and leaves local content untouched"
new_target '["base"]'
write "${TARGET}/AGENTS.md" '# Project' '' '<!-- BEGIN repo-baseline: rules -->' 'Old rules.' '<!-- END repo-baseline: rules -->' '' \
    'Local section.' '' '<!-- BEGIN repo-baseline: notes -->' '<!-- END repo-baseline: notes -->' '' 'Local end.'
write "${TARGET}/.editorconfig" '# BEGIN repo-baseline: editorconfig' 'root = false' '# END repo-baseline: editorconfig' '' \
    '[*.cs]' 'file_header_template = local'
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md '# Project' '' '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    'Local section.' '' '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->' '' \
    'Local end.'
expect_file .editorconfig '# BEGIN repo-baseline: editorconfig' 'root = true' '' '[*]' 'indent_style = space' \
    '# END repo-baseline: editorconfig' '' '[*.cs]' 'file_header_template = local'
run_tool sync "${TARGET}"
expect_status 0
expect_output "is up to date with v1.0.0"

test_case "sync: inserts missing blocks at the start and the end of local content"
new_target '["base", "extra"]'
write "${TARGET}/AGENTS.md" '# Project' '' 'Local text.'
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md '<!-- BEGIN repo-baseline: extra -->' 'Extra rules.' '<!-- END repo-baseline: extra -->' '' \
    '# Project' '' 'Local text.' '' \
    '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'

test_case "sync: removes blocks that no selected profile defines"
new_target '["base"]'
run_tool sync "${TARGET}"
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: extra -->' 'Extra rules.' '<!-- END repo-baseline: extra -->' '' \
    '# Project' '' '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->' '' \
    '<!-- BEGIN repo-baseline: legacy -->' 'Old.' '<!-- END repo-baseline: legacy -->'
write "${TARGET}/.github/review.md" '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: block extra: not defined by any selected profile"
expect_output "AGENTS.md: block legacy: not defined by any selected profile"
expect_output ".github/review.md: block review: not defined by any selected profile"
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md '# Project' '' '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'
[ -f "${TARGET}/.github/review.md" ] && [ ! -s "${TARGET}/.github/review.md" ] || fail "expected .github/review.md to be kept empty"
run_tool check "${TARGET}"
expect_status 0

test_case "check: ignores BOM and CRLF line endings, but not a missing final newline; sync writes LF"
new_target '["base"]'
run_tool sync "${TARGET}"
printf '\xEF\xBB\xBF' > "${TARGET}/converted"
sed 's/$/\r/' "${TARGET}/AGENTS.md" >> "${TARGET}/converted"
mv "${TARGET}/converted" "${TARGET}/AGENTS.md"
sed -i 's/$/\r/' "${TARGET}/tool.sh"
printf '\xEF\xBB\xBFGuide v1.\n' > "${TARGET}/docs/GUIDE.md"
run_tool check "${TARGET}"
expect_status 0
printf 'Guide v1.' > "${TARGET}/docs/GUIDE.md"
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: differs from v1.0.0"
# A file that is not valid UTF-8 is compared byte for byte, even with the decoder's replacement characters.
printf '\xEF\xBF\xBDPNG\n\x1a\n\x00\xEF\xBF\xBD\xEF\xBF\xBD' > "${TARGET}/logo.png"
run_tool check "${TARGET}"
expect_output "logo.png: differs from v1.0.0"
run_tool sync "${TARGET}"
expect_status 0
expect_no_output "AGENTS.md"
expect_file tool.sh '#!/bin/bash' 'echo tool'
sed -i 's/Report notes\./Edited notes./' "${TARGET}/AGENTS.md"
run_tool sync "${TARGET}"
expect_status 0
expect_output "AGENTS.md: updated"
expect_file AGENTS.md '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'

test_case "check: reports every changed, missing and unknown file, block and executable bit"
new_target '["base", "extra"]'
run_tool sync "${TARGET}"
echo "local edit" >> "${TARGET}/docs/GUIDE.md"
chmod -x "${TARGET}/tool.sh"
rm "${TARGET}/.editorconfig"
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: rules -->' 'Edited.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: other -->' '<!-- END repo-baseline: other -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: differs from v1.0.0"
expect_output "tool.sh: executable bit differs from v1.0.0"
expect_output ".editorconfig: block editorconfig: missing"
expect_output "AGENTS.md: block rules: differs from v1.0.0"
expect_output "AGENTS.md: block extra: missing"
expect_output "AGENTS.md: block notes: missing"
expect_output "AGENTS.md: block other: not defined by any selected profile"
expect_output "7 finding(s) against v1.0.0."
rm "${TARGET}/tool.sh"
run_tool check "${TARGET}"
expect_output "tool.sh: missing"
run_tool sync "${TARGET}"
expect_executable tool.sh
run_tool check "${TARGET}"
expect_status 0

test_case "check and sync: report malformed markers; sync then writes nothing"
new_target '["base"]'
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: rules -->' 'Rules.' '' \
    '<!-- BEGIN repo-baseline: notes -->' '<!-- END repo-baseline: notes -->' '<!-- END repo-baseline: other -->'
write "${TARGET}/.editorconfig" '# BEGIN repo-baseline: editorconfig' '# END repo-baseline: editorconfig' \
    '# BEGIN repo-baseline: editorconfig' '# END repo-baseline: editorconfig'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: block notes: BEGIN marker on line 4 is nested in block rules from line 1"
expect_output "AGENTS.md: block rules: BEGIN marker on line 1 is closed by the END marker of block notes on line 5"
expect_output "AGENTS.md: block other: END marker on line 6 has no BEGIN marker"
expect_output ".editorconfig: block editorconfig: defined twice, on lines 1 and 3"
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: rules -->' 'Rules.'
run_tool check "${TARGET}"
expect_output "AGENTS.md: block rules: BEGIN marker on line 1 has no END marker"
run_tool sync "${TARGET}" 1.1.0
expect_status 2
expect_output "error: AGENTS.md: block rules: BEGIN marker on line 1 has no END marker"
expect_output "error: sync wrote nothing because of the problems above."
expect_no_file tool.sh
expect_no_file docs/GUIDE.md
expect_file AGENTS.md '<!-- BEGIN repo-baseline: rules -->' 'Rules.'
expect_file .repo-baseline.json '{' '  "version": "1.0.0",' '  "profiles": ["base"]' '}'

test_case "check: ReSharper settings need exactly one solution"
new_target '["net"]'
run_tool sync "${TARGET}"
run_tool check "${TARGET}"
expect_status 1
expect_output "*.slnx: no solution in the repository root"
touch "${TARGET}/A.slnx" "${TARGET}/B.slnx"
run_tool check "${TARGET}"
expect_output "*.slnx: several solutions in the repository root (A.slnx, B.slnx)"
rm "${TARGET}/B.slnx"
run_tool check "${TARGET}"
expect_output "A.slnx.DotSettings: missing"

test_case "check: ReSharper settings must inject the shared layer and not redefine its keys"
new_target '["net"]'
run_tool sync "${TARGET}"
touch "${TARGET}/Sample.slnx"
write "${TARGET}/tests/Directory.Build.props" '<Project>' '  <Import Project="../.repo-baseline/Tests.props" />' '</Project>'
write "${TARGET}/Directory.Packages.props" '<Project>' '  <ItemGroup>' '    <PackageVersion Include="nunit" Version="4.0.0" />' \
    '    <PackageVersion Include="FluentAssertions" Version="7.0.0" />' '  </ItemGroup>' '</Project>'
xmlns='xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:s="clr-namespace:System;assembly=mscorlib" xmlns:wpf="http://schemas.microsoft.com/winfx/2006/xaml/presentation"'
layer='/Default/Environment/InjectedLayers/FileInjectedLayer/=ABC'
write "${TARGET}/Sample.slnx.DotSettings" "<wpf:ResourceDictionary xml:space=\"preserve\" ${xmlns}>" \
    "  <s:String x:Key=\"${layer}/RelativePath/@EntryValue\">..\\other\\ReSharper.DotSettings</s:String>" \
    '  <s:Boolean x:Key="/Default/Shared/A/@EntryValue">False</s:Boolean>' \
    '  <s:Boolean x:Key="/Default/Local/Word/@EntryValue">True</s:Boolean>' \
    '</wpf:ResourceDictionary>'
run_tool check "${TARGET}"
expect_status 1
expect_output 'Sample.slnx.DotSettings: does not inject ..\.repo-baseline\ReSharper.DotSettings'
expect_output "Sample.slnx.DotSettings: key /Default/Shared/A/@EntryValue: redefines a shared key"
expect_no_output "/Default/Local/Word"
expect_no_output "InjectedLayers"
write "${TARGET}/Sample.slnx.DotSettings" "<wpf:ResourceDictionary xml:space=\"preserve\" ${xmlns}>" \
    "  <s:String x:Key=\"${layer}/RelativePath/@EntryValue\">..\\.repo-baseline\\ReSharper.DotSettings</s:String>" \
    "  <s:Boolean x:Key=\"/Default/Environment/InjectedLayers/FileInjectedLayer/=OTHER/@KeyIndexDefined\">True</s:Boolean>" \
    '</wpf:ResourceDictionary>'
run_tool check "${TARGET}"
expect_status 1
expect_output 'Sample.slnx.DotSettings: does not inject ..\.repo-baseline\ReSharper.DotSettings'
# A key with an encoded trailing newline is a different key, which ReSharper does not recognize.
write "${TARGET}/Sample.slnx.DotSettings" "<wpf:ResourceDictionary xml:space=\"preserve\" ${xmlns}>" \
    "  <s:Boolean x:Key=\"${layer}/@KeyIndexDefined\">True</s:Boolean>" \
    "  <s:String x:Key=\"${layer}/RelativePath/@EntryValue&#xA;\">..\\.repo-baseline\\ReSharper.DotSettings</s:String>" \
    '</wpf:ResourceDictionary>'
run_tool check "${TARGET}"
expect_status 1
expect_output 'Sample.slnx.DotSettings: does not inject ..\.repo-baseline\ReSharper.DotSettings'
write "${TARGET}/Sample.slnx.DotSettings" "<wpf:ResourceDictionary xml:space=\"preserve\" ${xmlns}>" \
    "  <s:Boolean x:Key=\"${layer}/@KeyIndexDefined\">True</s:Boolean>" \
    "  <s:String x:Key=\"${layer}/RelativePath/@EntryValue\">..\\.repo-baseline\\ReSharper.DotSettings</s:String>" \
    '  <s:Boolean x:Key="/Default/Local/Word/@EntryValue">True</s:Boolean>' \
    '</wpf:ResourceDictionary>'
run_tool check "${TARGET}"
expect_status 0
# Later tests reuse these settings, which inject the shared layer correctly.
cp "${TARGET}/Sample.slnx.DotSettings" "${WORK}/valid-settings"
printf '<!-- \xE4 -->\n' >> "${TARGET}/Sample.slnx.DotSettings"
run_tool check "${TARGET}"
expect_status 1
expect_output "Sample.slnx.DotSettings: not valid XML"
sed -e 's/wpf:ResourceDictionary/Settings/g' "${WORK}/valid-settings" > "${TARGET}/Sample.slnx.DotSettings"
run_tool check "${TARGET}"
expect_status 1
expect_output "Sample.slnx.DotSettings: has no wpf:ResourceDictionary root"
cp "${WORK}/valid-settings" "${TARGET}/Sample.slnx.DotSettings"

test_case "check: every package of a synced .props file needs a PackageVersion"
new_target '["net"]'
run_tool sync "${TARGET}"
touch "${TARGET}/Sample.slnx"
cp "${WORK}/valid-settings" "${TARGET}/Sample.slnx.DotSettings"
run_tool check "${TARGET}"
expect_status 1
expect_output ".repo-baseline/Tests.props: package NUnit: no PackageVersion in Directory.Packages.props"
expect_output ".repo-baseline/Tests.props: package FluentAssertions: no PackageVersion in Directory.Packages.props"
write "${TARGET}/Directory.Packages.props" '<Project>' '  <ItemGroup>' '    <PackageVersion Include="nunit" Version="4.0.0" />' \
    '  </ItemGroup>' '</Project>'
run_tool check "${TARGET}"
expect_status 1
expect_no_output "package NUnit"
expect_output ".repo-baseline/Tests.props: package FluentAssertions: no PackageVersion in Directory.Packages.props"
printf '<!-- \xE4 -->\n' >> "${TARGET}/Directory.Packages.props"
run_tool check "${TARGET}"
expect_status 1
expect_output "Directory.Packages.props: not valid XML"

test_case "check: every synced .props file needs an import in its build file"
new_target '["net"]'
run_tool sync "${TARGET}"
touch "${TARGET}/Sample.slnx"
cp "${WORK}/valid-settings" "${TARGET}/Sample.slnx.DotSettings"
write "${TARGET}/Directory.Packages.props" '<Project>' '  <ItemGroup>' '    <PackageVersion Include="NUnit" Version="4.0.0" />' \
    '    <PackageVersion Include="FluentAssertions" Version="7.0.0" />' '  </ItemGroup>' '</Project>'
run_tool check "${TARGET}"
expect_status 1
expect_output "tests/Directory.Build.props: does not import .repo-baseline/Tests.props"
expect_no_output "Common.props"
expect_no_output "Packaging.props"
write "${TARGET}/tests/Directory.Build.props" '<Project>' '  <!-- <Import Project="../.repo-baseline/Tests.props" /> -->' \
    '  <Import Project="../.repo-baseline/Common.props" />' '</Project>'
run_tool check "${TARGET}"
expect_status 1
expect_output "tests/Directory.Build.props: does not import .repo-baseline/Tests.props"
write "${TARGET}/tests/Directory.Build.props" '<Project>' '  <ImportGroup>' \
    '    <Import Project="$(MSBuildThisFileDirectory)../.repo-baseline/Tests.props" />' '  </ImportGroup>' '</Project>'
run_tool check "${TARGET}"
expect_status 0
write "${TARGET}/tests/Directory.Build.props" '<Project>' '  <Import Project="$(MSBuildThisFileDirectory)..\.Repo-Baseline\Tests.props" />' '</Project>'
run_tool check "${TARGET}"
expect_status 0
printf '<!-- \xE4 -->\n' >> "${TARGET}/tests/Directory.Build.props"
run_tool check "${TARGET}"
expect_status 1
expect_output "tests/Directory.Build.props: not valid XML"
expect_no_output "does not import"

test_case "check and sync: a synced file or block target in another case is found and renamed"
new_target '["base"]'
write "${TARGET}/docs/guide.md" 'Guide v1.'
write "${TARGET}/TOOL.sh" 'echo old'
write "${TARGET}/agents.md" '# Local'
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: exists only as docs/guide.md"
expect_output "tool.sh: exists only as TOOL.sh"
expect_output "AGENTS.md: exists only as agents.md"
expect_no_output "AGENTS.md: block"
run_tool sync "${TARGET}"
expect_status 0
expect_output "docs/GUIDE.md: renamed from docs/guide.md"
expect_output "tool.sh: updated, renamed from TOOL.sh"
expect_output "AGENTS.md: updated, renamed from agents.md"
expect_no_file docs/guide.md
expect_no_file TOOL.sh
expect_no_file agents.md
expect_file docs/GUIDE.md 'Guide v1.'
expect_file tool.sh '#!/bin/bash' 'echo tool'
expect_executable tool.sh
expect_file AGENTS.md '# Local' '' '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'
run_tool check "${TARGET}"
expect_status 0

test_case "check and sync: several case variants, and problems in a variant, name the files found"
new_target '["base"]'
write "${TARGET}/docs/guide.md" 'One.'
write "${TARGET}/docs/Guide.md" 'Two.'
write "${TARGET}/agents.md" '<!-- BEGIN repo-baseline: rules -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: exists only as docs/Guide.md and docs/guide.md"
run_tool sync "${TARGET}"
expect_status 2
expect_output "error: docs/GUIDE.md: docs/Guide.md and docs/guide.md differ from it only in case, so it is unclear which one to replace"
expect_output "error: agents.md: block rules: BEGIN marker on line 1 has no END marker"
expect_output "sync wrote nothing because of the problems above."
expect_no_file tool.sh
expect_file docs/guide.md 'One.'
expect_file docs/Guide.md 'Two.'

test_case "sync: sets and clears only the executable bit"
new_target '["base"]'
run_tool sync "${TARGET}"
chmod -x "${TARGET}/tool.sh"
chmod +x "${TARGET}/docs/GUIDE.md"
run_tool check "${TARGET}"
expect_status 1
expect_output "tool.sh: executable bit differs from v1.0.0"
expect_output "docs/GUIDE.md: executable bit differs from v1.0.0"
run_tool sync "${TARGET}"
expect_status 0
expect_output "tool.sh: executable bit set"
expect_output "docs/GUIDE.md: executable bit cleared"
expect_executable tool.sh
[ ! -x "${TARGET}/docs/GUIDE.md" ] || fail "expected docs/GUIDE.md not to be executable"
run_tool check "${TARGET}"
expect_status 0

test_case "sync: keeps the newline of the last line when it removes a trailing block"
new_target '["base"]'
run_tool sync "${TARGET}"
printf '\n<!-- BEGIN repo-baseline: legacy -->\nOld.\n<!-- END repo-baseline: legacy -->' >> "${TARGET}/AGENTS.md"
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'

test_case "check and sync: a line that looks like a marker but is not one is malformed"
new_target '["base"]'
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: rules-->' 'Rules.' '  <!-- END repo-baseline: rules -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: line 1 looks like a block marker but is not one"
expect_output "AGENTS.md: line 3 looks like a block marker but is not one"
run_tool sync "${TARGET}"
expect_status 2
expect_no_file tool.sh
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline:  rules -->' 'Rules.' '<!-- END repo-baseline: rules  -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: line 1 looks like a block marker but is not one"
expect_output "AGENTS.md: line 3 looks like a block marker but is not one"
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: foo --> trailing -->' 'Local text.' '<!-- END repo-baseline: foo --> trailing -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: line 1 looks like a block marker but is not one"
run_tool sync "${TARGET}"
expect_status 2
expect_file AGENTS.md '<!-- BEGIN repo-baseline: foo --> trailing -->' 'Local text.' '<!-- END repo-baseline: foo --> trailing -->'

test_case "check and sync: a symbolic link is never written through"
new_target '["base"]'
run_tool sync "${TARGET}"
write "${TARGET}/AGENTS.md" '# Local' '' '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->'
rm "${TARGET}/docs/GUIDE.md"
ln -s ../AGENTS.md "${TARGET}/docs/GUIDE.md"
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: is a symbolic link; synced files must be regular files inside the repository"
run_tool sync "${TARGET}"
expect_status 2
expect_output "error: docs/GUIDE.md: is a symbolic link"
expect_output "error: sync wrote nothing because of the problems above."
expect_file AGENTS.md '# Local' '' '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->'

test_case "check and sync: a link in the path of a used target is refused, of an unused one ignored"
new_target '["base", "forge"]'
mkdir -p "${WORK}/outside-${TESTS}"
write "${WORK}/outside-${TESTS}/review.md" 'Outside.'
ln -s "${WORK}/outside-${TESTS}" "${TARGET}/.github"
run_tool check "${TARGET}"
expect_status 1
expect_output ".github/review.md: .github is a symbolic link"
run_tool sync "${TARGET}"
expect_status 2
expect_no_file tool.sh
write "${TARGET}/.repo-baseline.json" '{ "version": "1.0.0", "profiles": ["base"] }'
run_tool sync "${TARGET}"
expect_status 0
run_tool check "${TARGET}"
expect_status 0
[ "$(cat "${WORK}/outside-${TESTS}/review.md")" = "Outside." ] || fail "expected the linked file to be unchanged"

test_case "check and sync: a managed file must be valid UTF-8"
new_target '["base"]'
printf 'Local \xE4.\n' > "${TARGET}/AGENTS.md"
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: not valid UTF-8"
run_tool sync "${TARGET}"
expect_status 2
expect_output "error: AGENTS.md: not valid UTF-8"
[ "$(od -An -tx1 "${TARGET}/AGENTS.md" | tr -d ' \n')" = "4c6f63616c20e42e0a" ] || fail "expected AGENTS.md to be unchanged"
expect_no_file tool.sh

test_case "check and sync: an unused block target that is not valid UTF-8 is skipped"
new_target '["base"]'
mkdir -p "${TARGET}/.github"
printf 'Review \xE4.\n' > "${TARGET}/.github/review.md"
run_tool sync "${TARGET}"
expect_status 0
run_tool check "${TARGET}"
expect_status 0
[ "$(od -An -tx1 "${TARGET}/.github/review.md" | tr -d ' \n')" = "52657669657720e42e0a" ] || fail "expected .github/review.md to be unchanged"

test_case "sync: a directory or file in the way is a problem, and nothing is written"
new_target '["base", "forge"]'
mkdir -p "${TARGET}/docs/GUIDE.md"
touch "${TARGET}/.github"
run_tool sync "${TARGET}"
expect_status 2
expect_output "error: docs/GUIDE.md: is a directory"
expect_output "error: .github/review.md: .github is not a directory"
expect_no_file tool.sh
rmdir "${TARGET}/docs/GUIDE.md"
rm "${TARGET}/.github"
mkdir -p "${TARGET}/.github/review.md"
run_tool check "${TARGET}"
expect_output ".github/review.md: is a directory"

test_case "sync: creates a managed file in a missing directory"
new_target '["base", "forge"]'
run_tool sync "${TARGET}"
expect_status 0
expect_file .github/review.md '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->'

test_case "sync: keeps paragraphs apart when it removes a block"
new_target '["base"]'
write "${TARGET}/AGENTS.md" 'Paragraph A.' '<!-- BEGIN repo-baseline: legacy -->' 'Old.' '<!-- END repo-baseline: legacy -->' '' 'Paragraph B.'
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md 'Paragraph A.' '' 'Paragraph B.' '' \
    '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'

test_case "sync: treats a file of empty lines as empty"
new_target '["base"]'
printf '\n' > "${TARGET}/AGENTS.md"
run_tool sync "${TARGET}"
expect_status 0
expect_file AGENTS.md '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'

test_case "sync: a cleared whitespace-only file still ends with a newline"
new_target '["forge"]'
mkdir -p "${TARGET}/.github"
printf '  ' > "${TARGET}/.github/review.md"
run_tool sync "${TARGET}"
expect_status 0
expect_file .github/review.md '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->'

test_case "check and sync: near misses match whole words in any case, in both comment syntaxes"
new_target '["base"]'
run_tool sync "${TARGET}"
write "${TARGET}/.editorconfig" '#BEGIN repo-baseline: editorconfig' '# END repo-baseline: editorconfig' '# APPEND repo-baseline: not a marker'
write "${TARGET}/AGENTS.md" '<!-- begin repo-baseline: rules -->' '<!-- END  repo-baseline: rules -->'
run_tool check "${TARGET}"
expect_status 1
expect_output ".editorconfig: line 1 looks like a block marker but is not one; markers look like # BEGIN repo-baseline: <id>"
expect_no_output ".editorconfig: line 3"
expect_output "AGENTS.md: line 1 looks like a block marker but is not one"
expect_output "AGENTS.md: line 2 looks like a block marker but is not one"
run_tool sync "${TARGET}"
expect_status 2

test_case "check and sync: markers in Markdown code fences are content"
new_target '["base"]'
run_tool sync "${TARGET}"
write "${TARGET}/AGENTS.md" '# Project' '' 'Blocks look like this:' '' '```markdown' \
    '<!-- BEGIN repo-baseline: example -->' '<!-- END repo-baseline: example -->' '```' '' \
    '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'
cp "${TARGET}/AGENTS.md" "${WORK}/expected-${TESTS}"
run_tool check "${TARGET}"
expect_status 0
run_tool sync "${TARGET}"
expect_status 0
cmp -s "${WORK}/expected-${TESTS}" "${TARGET}/AGENTS.md" || fail "expected AGENTS.md to be unchanged"
write "${TARGET}/AGENTS.md" '~~~' '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->'
run_tool check "${TARGET}"
expect_status 1
expect_output "AGENTS.md: line 1 opens a code fence that is never closed, so block markers after it would be ignored"
run_tool sync "${TARGET}"
expect_status 2
write "${TARGET}/AGENTS.md" '# Project' '' '```'
run_tool sync "${TARGET}"
expect_status 2
expect_output "error: AGENTS.md: line 3 opens a code fence that is never closed"
write "${TARGET}/AGENTS.md" '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v1.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->' '' '```' 'Open until the end.'
run_tool check "${TARGET}"
expect_status 0
run_tool sync "${TARGET}"
expect_status 0
write "${TARGET}/.github/review.md" '# Review' '' '```'
run_tool sync "${TARGET}"
expect_status 0
run_tool check "${TARGET}"
expect_status 0
write "${TARGET}/AGENTS.md" '~~~' '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->'
run_tool sync "${TARGET}" --ref fenced-fragment
expect_status 2
expect_output "AGENTS.md: line 1 opens a code fence that is never closed"
write "${TARGET}/AGENTS.md" '# Project'
run_tool sync "${TARGET}" --ref fenced-fragment
expect_status 0
run_tool check "${TARGET}" --ref fenced-fragment
expect_status 0

test_case "sync: refuses a symbolic link as manifest when it writes a version, and removes a manifest BOM"
new_target '["base"]'
mv "${TARGET}/.repo-baseline.json" "${WORK}/manifest-${TESTS}.json"
ln -s "${WORK}/manifest-${TESTS}.json" "${TARGET}/.repo-baseline.json"
run_tool sync "${TARGET}" 1.1.0
expect_status 2
expect_output "error: .repo-baseline.json: is a symbolic link"
expect_no_file tool.sh
rm "${TARGET}/.repo-baseline.json"
printf '\xEF\xBB\xBF{ "version": "1.0.0", "profiles": ["base"] }\n' > "${TARGET}/.repo-baseline.json"
run_tool sync "${TARGET}" 1.1.0
expect_status 0
expect_file .repo-baseline.json '{ "version": "1.1.0", "profiles": ["base"] }'

test_case "sync: reports a failed write and how many files it wrote before"
if [ "$(id -u)" -eq 0 ]; then
    echo "  skipped: root can write to read-only directories"
else
    new_target '["base"]'
    chmod a-w "${TARGET}"
    run_tool sync "${TARGET}"
    chmod u+w "${TARGET}"
    expect_status 2
    expect_output "error: Cannot write docs/GUIDE.md: "
    expect_output "sync stopped after writing 0 other file(s)."
fi

test_case "errors: invalid profiles are source errors"
new_target '["base", "extra"]'
run_tool check "${TARGET}" --ref marker-fragment
expect_status 2
expect_output "marker-fragment: line 3 of the base fragment of block notes for AGENTS.md looks like a block marker."
run_tool check "${TARGET}" --ref overlap
expect_status 2
expect_output "overlap: .github/review.md is both a synced file and a block target."
run_tool check "${TARGET}" --ref conflicting-position
expect_status 2
expect_output "conflicting-position: block rules for AGENTS.md has position end in profile base but start in profile extra."
run_tool check "${TARGET}" --ref duplicate-block
expect_status 2
expect_output "block rules for AGENTS.md is defined more than once"
run_tool check "${TARGET}" --ref array-profile
expect_status 2
expect_output "profiles/base/profile.json is invalid: 'blocks' must be an array."
run_tool check "${TARGET}" --ref path-collision
expect_status 2
expect_output "path-collision: docs is a file, but docs/GUIDE.md needs it to be a directory."
run_tool check "${TARGET}" --ref manifest-file
expect_status 2
expect_output "manifest-file: a profile provides .repo-baseline.json, which belongs to the target repository."
run_tool check "${TARGET}" --ref backslash-path
expect_status 2
expect_output 'backslash-path: profiles/base/files/..\outside.txt is not a valid target path'
run_tool check "${TARGET}" --ref drive-file
expect_status 2
expect_output "drive-file: profiles/base/files/C:/outside.txt is not a valid target path"
run_tool check "${TARGET}" --ref drive-block
expect_status 2
expect_output "drive-block: profiles/base/profile.json is invalid: block rules needs relative 'file' and 'source' paths inside the repository."
run_tool check "${TARGET}" --ref case-collision
expect_status 2
expect_output "case-collision: tool.sh and TOOL.sh differ only in case or Unicode normalization."
run_tool check "${TARGET}" --ref case-parent
expect_status 2
expect_output "case-parent: Docs is a file, but docs/GUIDE.md needs it to be a directory."
run_tool check "${TARGET}" --ref case-unselected
expect_status 2
expect_output "case-unselected: .github/Review.md and .github/review.md differ only in case or Unicode normalization."
run_tool check "${TARGET}" --ref normalization-collision
expect_status 2
expect_output "differ only in case or Unicode normalization."
run_tool check "${TARGET}" --ref latin1-fragment
expect_status 2
expect_output "latin1-fragment: fragment profiles/base/blocks/notes.md of block notes is not valid UTF-8."
run_tool check "${TARGET}" --ref device-name
expect_status 2
expect_output "device-name: profiles/base/files/docs/NUL.md is not a valid target path"
run_tool check "${TARGET}" --ref trailing-dot
expect_status 2
expect_output "trailing-dot: profiles/base/files/docs. is not a valid target path"
run_tool check "${TARGET}" --ref symlink-fragment
expect_status 2
expect_output "symlink-fragment: profiles/base/blocks/notes.md has mode 120000; only regular files are supported."
run_tool check "${TARGET}" --ref forbidden-character
expect_status 2
expect_output "forbidden-character: profiles/base/files/docs/a?.md is not a valid target path"
run_tool check "${TARGET}" --ref superscript-device
expect_status 2
expect_output "superscript-device: profiles/base/files/docs/COM"
expect_output ".md is not a valid target path"
run_tool check "${TARGET}" --ref dotdot-block
expect_status 2
expect_output "dotdot-block: profiles/base/profile.json is invalid: block rules needs relative 'file' and 'source' paths inside the repository."
run_tool check "${TARGET}" --ref console-device
expect_status 2
expect_output 'console-device: profiles/base/files/docs/CONIN$.md is not a valid target path'
run_tool check "${TARGET}" --ref newline-id
expect_status 2
expect_output "is not a valid block ID."
run_tool check "${TARGET}" --ref latin1-path
expect_status 2
expect_output "latin1-path: a path under profiles/ is not valid UTF-8."
run_tool check "${TARGET}" --ref unclosed-fence
expect_status 2
expect_output "unclosed-fence: line 3 of the base fragment of block notes for AGENTS.md opens a code fence that is never closed."

test_case "sync: a file directly under profiles/ is not a profile"
new_target '["base"]'
run_tool sync "${TARGET}" --ref profiles-readme
expect_status 0
expect_file docs/GUIDE.md 'Guide unreleased.'

test_case "sync: ignores Git variables that point to another repository"
new_target '["base"]'
export GIT_DIR="${WORK}/no-such-repository" GIT_WORK_TREE="${WORK}"
run_tool sync "${TARGET}"
unset GIT_DIR GIT_WORK_TREE
expect_status 0
expect_file docs/GUIDE.md 'Guide v1.'

test_case "sync: writes a given version to the manifest and changes nothing else in it"
new_target '["base"]'
write "${TARGET}/.repo-baseline.json" '{' '  "version": "1.0.0",' '  "profiles": ["base"],' \
    '  "inspection": { "suppressedIds": [], "version": "keep" }' '}'
run_tool sync "${TARGET}" v1.1.0
expect_status 0
expect_file .repo-baseline.json '{' '  "version": "1.1.0",' '  "profiles": ["base"],' \
    '  "inspection": { "suppressedIds": [], "version": "keep" }' '}'
expect_file docs/GUIDE.md 'Guide v2.'
expect_file AGENTS.md '<!-- BEGIN repo-baseline: rules -->' '## Rules' '' 'Rules v2.' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: notes -->' '## Notes' '' 'Report notes.' '<!-- END repo-baseline: notes -->'
run_tool check "${TARGET}"
expect_status 0
expect_output "matches v1.1.0"

test_case "sync and check: --ref reads another ref and never changes the manifest"
new_target '["base"]'
run_tool sync "${TARGET}" --ref main
expect_status 0
expect_file docs/GUIDE.md 'Guide unreleased.'
expect_file .repo-baseline.json '{' '  "version": "1.0.0",' '  "profiles": ["base"]' '}'
run_tool check "${TARGET}" --ref=main
expect_status 0
expect_output "matches main"
run_tool check "${TARGET}"
expect_status 1
expect_output "docs/GUIDE.md: differs from v1.0.0"
run_tool sync "${TARGET}" 1.1.0 --ref main
expect_status 2
expect_output "<version> and --ref cannot be combined."

test_case "check and sync: a former synced file is replaced with its blocks, and local content added later stays"
new_target '["base"]'
run_tool sync "${TARGET}" --ref guide-header
expect_status 0
expect_file docs/GUIDE.md "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Guide with header.'
run_tool check "${TARGET}" --ref guide-block
expect_status 1
expect_output "docs/GUIDE.md: still the synced file of an earlier release; run sync to replace it with its blocks"
expect_no_output "block guide: missing"
run_tool sync "${TARGET}" --ref guide-block
expect_status 0
expect_output "docs/GUIDE.md: replaced, it was a synced file"
expect_file docs/GUIDE.md '<!-- BEGIN repo-baseline: guide -->' '## Guide' '<!-- END repo-baseline: guide -->' '' \
    '<!-- BEGIN repo-baseline: guide-notes -->' 'Guide notes.' '<!-- END repo-baseline: guide-notes -->'
run_tool check "${TARGET}" --ref guide-block
expect_status 0
write "${TARGET}/docs/GUIDE.md" '<!-- BEGIN repo-baseline: guide -->' '## Guide' '<!-- END repo-baseline: guide -->' '' \
    '### Local Rules' '' 'Local rule.' '' '<!-- BEGIN repo-baseline: guide-notes -->' 'Guide notes.' '<!-- END repo-baseline: guide-notes -->'
cp "${TARGET}/docs/GUIDE.md" "${WORK}/expected-${TESTS}"
run_tool sync "${TARGET}" --ref guide-block
expect_status 0
cmp -s "${WORK}/expected-${TESTS}" "${TARGET}/docs/GUIDE.md" || fail "expected the local rule to stay"
run_tool check "${TARGET}" --ref guide-block
expect_status 0

test_case "check and sync: only a complete header on the first line makes a former synced file"
new_target '["base"]'
for content in 'Local guide.' '<!-- Managed by repo-baseline. -->' "# Local guide|<!-- ${WHOLE_FILE_HEADER} -->"; do
    IFS='|' read -r -a lines <<< "${content}"
    write "${TARGET}/docs/GUIDE.md" "${lines[@]}"
    run_tool check "${TARGET}" --ref guide-block
    expect_status 1
    expect_output "docs/GUIDE.md: block guide: missing"
    expect_no_output "still the synced file"
    run_tool sync "${TARGET}" --ref guide-block
    expect_status 0
    expect_file docs/GUIDE.md '<!-- BEGIN repo-baseline: guide -->' '## Guide' '<!-- END repo-baseline: guide -->' '' "${lines[@]}" '' \
        '<!-- BEGIN repo-baseline: guide-notes -->' 'Guide notes.' '<!-- END repo-baseline: guide-notes -->'
done

test_case "check and sync: an open fence in a former synced file is replaced, markers hidden by it still stop sync"
new_target '["base"]'
write "${TARGET}/docs/GUIDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' '```' 'Open until the end.'
run_tool check "${TARGET}" --ref guide-block
expect_status 1
expect_output "docs/GUIDE.md: still the synced file of an earlier release; run sync to replace it with its blocks"
expect_no_output "opens a code fence"
run_tool sync "${TARGET}" --ref guide-block
expect_status 0
expect_output "docs/GUIDE.md: replaced, it was a synced file"
run_tool check "${TARGET}" --ref guide-block
expect_status 0
write "${TARGET}/docs/GUIDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' '```' '<!-- BEGIN repo-baseline: guide -->'
cp "${TARGET}/docs/GUIDE.md" "${WORK}/expected-${TESTS}"
run_tool check "${TARGET}" --ref guide-block
expect_status 1
expect_output "docs/GUIDE.md: line 3 opens a code fence that is never closed, so block markers after it would be ignored"
run_tool sync "${TARGET}" --ref guide-block
expect_status 2
expect_output "error: docs/GUIDE.md: line 3 opens a code fence that is never closed"
cmp -s "${WORK}/expected-${TESTS}" "${TARGET}/docs/GUIDE.md" || fail "expected docs/GUIDE.md to be unchanged"

test_case "check and sync: a malformed marker in a former synced file still stops sync"
new_target '["base"]'
write "${TARGET}/docs/GUIDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '<!-- BEGIN repo-baseline: guide -->' 'Guide with header.'
cp "${TARGET}/docs/GUIDE.md" "${WORK}/expected-${TESTS}"
run_tool check "${TARGET}" --ref guide-block
expect_status 1
expect_output "docs/GUIDE.md: block guide: BEGIN marker on line 2 has no END marker"
expect_no_output "still the synced file"
run_tool sync "${TARGET}" --ref guide-block
expect_status 2
expect_output "error: docs/GUIDE.md: block guide: BEGIN marker on line 2 has no END marker"
cmp -s "${WORK}/expected-${TESTS}" "${TARGET}/docs/GUIDE.md" || fail "expected docs/GUIDE.md to be unchanged"

test_case "check and sync: a former synced file whose block no selected profile defines stays as it is"
new_target '["extra"]'
write "${TARGET}/docs/GUIDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Guide with header.'
run_tool sync "${TARGET}" --ref guide-block
expect_status 0
expect_file docs/GUIDE.md "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Guide with header.'
run_tool check "${TARGET}" --ref guide-block
expect_status 0
expect_no_output "docs/GUIDE.md"

test_case "check and sync: a former synced file in another case is replaced and renamed"
new_target '["base"]'
write "${TARGET}/docs/guide.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Guide with header.'
run_tool check "${TARGET}" --ref guide-block
expect_status 1
expect_output "docs/GUIDE.md: exists only as docs/guide.md"
run_tool sync "${TARGET}" --ref guide-block
expect_status 0
expect_output "docs/GUIDE.md: replaced, it was a synced file, renamed from docs/guide.md"
expect_no_file docs/guide.md
expect_file docs/GUIDE.md '<!-- BEGIN repo-baseline: guide -->' '## Guide' '<!-- END repo-baseline: guide -->' '' \
    '<!-- BEGIN repo-baseline: guide-notes -->' 'Guide notes.' '<!-- END repo-baseline: guide-notes -->'
run_tool check "${TARGET}" --ref guide-block
expect_status 0

test_case "errors: usage, a missing tag or ref, an invalid manifest and an unknown profile"
new_target '["base"]' 9.9.9
run_tool check
expect_status 2
expect_output "check needs the path of the target repository."
run_tool verify "${TARGET}"
expect_status 2
expect_output "Unknown command 'verify'."
run_tool check ""
expect_status 2
expect_output "check needs the path of the target repository."
run_tool check "${TARGET}" --force
expect_status 2
expect_output "Unknown option '--force'."
run_tool check "${TARGET}" --ref main --ref v1.0.0
expect_status 2
expect_output "--ref is given more than once."
run_tool sync "${TARGET}" '1.0/0'
expect_status 2
expect_output "'1.0/0' is not a valid version."
run_tool sync "${TARGET}" vv1
expect_status 2
expect_output "'vv1' is not a valid version."
run_tool check "${TARGET}"
expect_status 2
expect_output "tag v9.9.9 not found"
run_tool check "${TARGET}" --ref does-not-exist
expect_status 2
expect_output "ref does-not-exist not found"
write "${TARGET}/.repo-baseline.json" '{ "version": "1.0.0", "profiles": ["base", "nope"] }'
run_tool sync "${TARGET}"
expect_status 2
expect_output "Unknown profile(s) nope; v1.0.0 has base, extra, forge, net."
expect_no_file tool.sh
write "${TARGET}/.repo-baseline.json" '{ "version": "1.0.0", "profiles": "base" }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid: 'profiles' must be a non-empty array."
write "${TARGET}/.repo-baseline.json" '{ "version": "v1.0.0", "profiles": ["base"] }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid: 'version' must not start with 'v'; write \"1.0.0\"."
write "${TARGET}/.repo-baseline.json" '{ "version": "v", "profiles": ["base"] }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid: 'v' is not a valid version."
write "${TARGET}/.repo-baseline.json" '{ "version": "1.0.0\n", "profiles": ["base"] }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is not a valid version."
write "${TARGET}/.repo-baseline.json" '{ "version": "1.1.0~1", "profiles": ["base"] }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid: '1.1.0~1' is not a valid version."
write "${TARGET}/.repo-baseline.json" '{ "version": "1.0.0", "profiles": ["base"], "version": "1.1.0" }'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid: key 'version' appears more than once."
write "${TARGET}/.repo-baseline.json" 'not json'
run_tool check "${TARGET}"
expect_status 2
expect_output "is invalid"
rm "${TARGET}/.repo-baseline.json"
run_tool check "${TARGET}"
expect_status 2
expect_output ".repo-baseline.json not found"

test_case "errors: a block target without a marker syntax is a source error"
new_target '["base"]'
run_tool check "${TARGET}" --ref broken
expect_status 2
expect_output "broken: no block marker syntax is defined for notes.txt."

test_case "archive: sync and check read the release archive of the pinned version from the cache"
pack_release v1.1.0 1.1.0
new_target '["base", "extra"]' 1.1.0
run_tool_with_archives sync "${TARGET}"
expect_status 0
expect_output "v1.1.0"
expect_file docs/GUIDE.md 'Guide v2.'
expect_executable tool.sh
run_tool_with_archives check "${TARGET}"
expect_status 0

test_case "archive: a release that needs a newer tool is refused, and nothing is written"
pack_release newer-tool 1.2.0
new_target '["base", "extra"]' 1.2.0
run_tool_with_archives sync "${TARGET}"
expect_status 2
expect_output "error: v1.2.0 needs repo-baseline 99.0.0 or later; this is 0.0.0-dev."
expect_no_file docs/GUIDE.md
run_tool_with_archives check "${TARGET}"
expect_status 2

test_case "archive: --ref needs --checkout"
new_target '["base"]' 1.1.0
run_tool_with_archives check "${TARGET}" --ref main
expect_status 2
expect_output "error: --ref reads a Git ref of a repo-baseline checkout and needs --checkout <path>."

test_case "errors: --checkout needs the path of a usable repo-baseline checkout"
new_target '["base"]' 1.1.0
run_tool_with_archives check "${TARGET}" --checkout ''
expect_status 2
expect_output "error: --checkout needs the path of a repo-baseline checkout."
run_tool_with_archives check "${TARGET}" --checkout "${WORK}/missing"
expect_status 2
expect_output "error: repo-baseline checkout ${WORK}/missing does not exist."
# Outside this repository, because every directory below tmp/ is inside its checkout.
NOT_A_CHECKOUT="$(mktemp -d)"
run_tool_with_archives check "${TARGET}" --checkout "${NOT_A_CHECKOUT}"
rm -rf "${NOT_A_CHECKOUT}"
expect_status 2
expect_output "error: ${NOT_A_CHECKOUT} is not inside a usable Git checkout of repo-baseline:"

# A smoke test of the README's CI snippet: the packed tool, restored through a tool manifest from a local package
# source, run in the target repository. The target's own build files do not reach the tool. CI passes the package it
# packed, which the release workflows publish, in TOOL_PACKAGE_DIR and its version in TOOL_PACKAGE_VERSION. Without
# them, the test packs the tool with the version 0.0.0-dev into its own folder, because NuGet would otherwise reuse a
# package of an earlier run with the same version.
test_case "packed tool: restores through a tool manifest and syncs and checks the target it runs in"
if [ -n "${TOOL_PACKAGE_DIR:-}" ]; then
    PACKAGES="$(cd "${TOOL_PACKAGE_DIR}" && pwd)"
    PACKAGE_VERSION="${TOOL_PACKAGE_VERSION}"
else
    PACKAGES="${WORK}/packages"
    PACKAGE_VERSION=0.0.0-dev
    if ! pack_log=$(dotnet pack "${ROOT}/src/RepoBaseline/RepoBaseline.csproj" -o "${PACKAGES}" 2>&1); then
        echo "Packing the tool failed:"
        echo "${pack_log}"
        exit 1
    fi
fi
new_target '["base", "extra"]' 1.1.0
write "${TARGET}/Directory.Build.props" 'This would break any build that imports it.'
write "${TARGET}/nuget.config" '<?xml version="1.0" encoding="utf-8"?>' '<configuration>' '  <packageSources>' '    <clear />' \
    "    <add key=\"local\" value=\"${PACKAGES}\" />" '  </packageSources>' '</configuration>'
write "${TARGET}/dotnet-tools.json" '{' '  "version": 1,' '  "isRoot": true,' '  "tools": {' '    "chaos.repobaseline": {' \
    "      \"version\": \"${PACKAGE_VERSION}\"," '      "commands": [ "repo-baseline" ],' '      "rollForward": false' '    }' '  }' '}'
set +e
# The CLI caches tool executable paths by version, even when the package source changes.
OUTPUT=$(cd "${TARGET}" && export DOTNET_CLI_HOME="${WORK}/cli-home" NUGET_PACKAGES="${WORK}/nuget-packages" REPO_BASELINE_CACHE="${CACHE}" \
    && { dotnet tool restore && dotnet repo-baseline sync . && dotnet repo-baseline check .; } 2>&1)
STATUS=$?
set -e
expect_status 0
expect_output "matches v1.1.0."
expect_file docs/GUIDE.md 'Guide v2.'

# The init fixture uses the profile names that init selects: common, dotnet, dotnet-nuget, github and gitlab.
#   common        a whole file, two blocks, and templates for AGENTS.md, .gitignore, README.md and LICENSE
#   dotnet        shared ReSharper settings and test packages, a block, and templates that replace AGENTS.md and
#                 use every placeholder, including {{Name}} in file names
#   dotnet-nuget  a synced .props file and a template that replaces src/Directory.Build.props
#   github        a block in a file without a template
#   gitlab        nothing
INIT_BASELINE="${WORK}/init-baseline"
XMLNS='xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:s="clr-namespace:System;assembly=mscorlib" xmlns:wpf="http://schemas.microsoft.com/winfx/2006/xaml/presentation"'
LAYER='/Default/Environment/InjectedLayers/FileInjectedLayer/={{LayerGuid}}'
YEAR="$(date +%Y)"
NOTICE='\nThis file is licensed under the MIT license. See LICENSE in the project root for more information.'

build_init_baseline() {
    mkdir -p "${INIT_BASELINE}"
    git -C "${INIT_BASELINE}" init --quiet --initial-branch=main
    git -C "${INIT_BASELINE}" config user.email test@example.invalid
    git -C "${INIT_BASELINE}" config user.name test

    local profiles="${INIT_BASELINE}/profiles"
    write "${profiles}/common/profile.json" '{' '  "blocks": [' \
        '    { "id": "gitignore", "file": ".gitignore", "source": "blocks/gitignore.gitignore", "position": "start" },' \
        '    { "id": "rules", "file": "AGENTS.md", "source": "blocks/rules.md", "position": "end" }' \
        '  ]' '}'
    write "${profiles}/common/blocks/gitignore.gitignore" '/tmp/'
    write "${profiles}/common/blocks/rules.md" '## Rules'
    write "${profiles}/common/files/CLAUDE.md" 'Read AGENTS.md.'
    write "${profiles}/common/templates/AGENTS.md" '# {{Name}}' '' '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->'
    write "${profiles}/common/templates/.gitignore" '# BEGIN repo-baseline: gitignore' '# END repo-baseline: gitignore' '' '.idea/'
    write "${profiles}/common/templates/README.md" '# {{Name}}' '' 'Source: {{RepositoryUrl}}' 'Tool: {{ToolVersion}}'
    write "${profiles}/common/templates/LICENSE" 'Copyright (c) {{Year}} Holder'

    write "${profiles}/dotnet/profile.json" '{' '  "blocks": [' \
        '    { "id": "code-style", "file": "AGENTS.md", "source": "blocks/code-style.md", "position": "end" }' \
        '  ]' '}'
    write "${profiles}/dotnet/blocks/code-style.md" '## Code style'
    write "${profiles}/dotnet/files/.repo-baseline/ReSharper.DotSettings" \
        "<wpf:ResourceDictionary xml:space=\"preserve\" ${XMLNS}>" \
        '  <s:Boolean x:Key="/Default/Shared/A/@EntryValue">True</s:Boolean>' \
        '</wpf:ResourceDictionary>'
    write "${profiles}/dotnet/files/.repo-baseline/Tests.props" \
        '<Project>' '  <ItemGroup>' '    <PackageReference Include="NUnit" />' '  </ItemGroup>' '</Project>'
    write "${profiles}/dotnet/files/cleanup.sh" '#!/bin/bash' 'echo cleanup'
    chmod +x "${profiles}/dotnet/files/cleanup.sh"
    write "${profiles}/dotnet/templates/AGENTS.md" '# {{Name}}' '' 'Run `dotnet test {{Name}}.slnx`.' '' \
        '<!-- BEGIN repo-baseline: rules -->' '<!-- END repo-baseline: rules -->' '' \
        '<!-- BEGIN repo-baseline: code-style -->' '<!-- END repo-baseline: code-style -->'
    write "${profiles}/dotnet/templates/.editorconfig" '[*.cs]' 'file_header_template = Copyright (c) {{Year}} Holder.{{LicenseNotice}}'
    write "${profiles}/dotnet/templates/{{Name}}.slnx" '<Solution>' '</Solution>'
    write "${profiles}/dotnet/templates/{{Name}}.slnx.DotSettings" "<wpf:ResourceDictionary xml:space=\"preserve\" ${XMLNS}>" \
        "  <s:Boolean x:Key=\"${LAYER}/@KeyIndexDefined\">True</s:Boolean>" \
        "  <s:String x:Key=\"${LAYER}/RelativePath/@EntryValue\">..\\.repo-baseline\\ReSharper.DotSettings</s:String>" \
        '</wpf:ResourceDictionary>'
    write "${profiles}/dotnet/templates/Directory.Build.props" '<Project>' '  <PropertyGroup>' '    {{TargetFrameworkProperties}}' \
        '  </PropertyGroup>' '</Project>'
    write "${profiles}/dotnet/templates/Directory.Packages.props" '<Project>' '  <ItemGroup>' \
        '    <PackageVersion Include="NUnit" Version="4.0.0" />' '  </ItemGroup>' '</Project>'
    write "${profiles}/dotnet/templates/nuget.config" '<configuration />'
    write "${profiles}/dotnet/templates/src/Directory.Build.props" '<Project>' '  <PropertyGroup>' '    <Packable>false</Packable>' \
        '  </PropertyGroup>' '  {{SourceLinkGitLabHost}}' '</Project>'
    write "${profiles}/dotnet/templates/tests/Directory.Build.props" '<Project>' \
        '  <Import Project="$(MSBuildThisFileDirectory)../.repo-baseline/Tests.props" />' '</Project>'

    write "${profiles}/dotnet-nuget/profile.json" '{ "blocks": [] }'
    write "${profiles}/dotnet-nuget/files/.repo-baseline/Packaging.props" '<Project />'
    write "${profiles}/dotnet-nuget/templates/src/Directory.Build.props" '<Project>' \
        '  <Import Project="$(MSBuildThisFileDirectory)../.repo-baseline/Packaging.props" />' '  <PropertyGroup>' '    <Packable>true</Packable>' \
        '    <PackageProjectUrl>{{RepositoryUrl}}</PackageProjectUrl>' '  </PropertyGroup>' '  {{SourceLinkGitLabHost}}' '</Project>'

    write "${profiles}/github/profile.json" '{' '  "blocks": [' \
        '    { "id": "review", "file": ".github/review.md", "source": "blocks/review.md", "position": "start" }' \
        '  ]' '}'
    write "${profiles}/github/blocks/review.md" 'Review rules.'
    write "${profiles}/gitlab/profile.json" '{ "blocks": [] }'

    commit "${INIT_BASELINE}" v1.0.0
    git -C "${INIT_BASELINE}" tag v1.0.0

    init_fixture_ref unknown-placeholder write "${profiles}/common/templates/README.md" '# {{Title}}'
    init_fixture_ref stray-braces write "${profiles}/common/templates/README.md" '# {{ Name }}'
    init_fixture_ref path-placeholder write "${profiles}/common/templates/{{Year}}.md" 'Year.'
    init_fixture_ref latin1-template latin1_file "${profiles}/common/templates/README.md"
    init_fixture_ref template-synced write "${profiles}/dotnet/templates/CLAUDE.md" 'Template.'
    init_fixture_ref template-manifest write "${profiles}/common/templates/.repo-baseline.json" '{}'
    init_fixture_ref template-key write "${profiles}/dotnet-nuget/templates/{{Name}}.snk" 'Key.'
    init_fixture_ref template-case write "${profiles}/dotnet/templates/readme.md" 'Readme.'
    init_fixture_ref template-markers write "${profiles}/common/templates/.gitignore" '# BEGIN repo-baseline: gitignore' '.idea/'
    init_fixture_ref template-invalid-path write "${profiles}/dotnet/templates/docs." 'Dot.'
    init_fixture_ref gitignore-directory gitignore_directory "${profiles}"
    init_fixture_ref claude-block claude_block "${profiles}"
}

# Turns the whole file CLAUDE.md, which has no template, into a block target.
claude_block() {
    rm "$1/common/files/CLAUDE.md"
    sed -i 's|^  "blocks": \[$|&\n    { "id": "claude", "file": "CLAUDE.md", "source": "blocks/claude.md", "position": "start" },|' "$1/common/profile.json"
    write "$1/common/blocks/claude.md" 'Read AGENTS.md.'
}

# Makes .gitignore neither a block target nor a template, and syncs a file below it, so that only the key's .gitignore
# entry needs .gitignore to be a file.
gitignore_directory() {
    sed -i '/"id": "gitignore"/d' "$1/common/profile.json"
    rm "$1/common/templates/.gitignore"
    write "$1/dotnet/files/.gitignore/rules" 'Rules.'
}

# Creates a ref from main of the init fixture whose only commit runs the given command.
init_fixture_ref() {
    local name="$1"
    shift
    git -C "${INIT_BASELINE}" switch --quiet -c "${name}" main
    "$@"
    commit "${INIT_BASELINE}" "${name}"
    git -C "${INIT_BASELINE}" switch --quiet main
}

# Creates an empty target repository without a manifest; the optional argument tells several apart within one test.
new_empty_target() {
    TARGET="${WORK}/target-${TESTS}${1:-}"
    mkdir -p "${TARGET}"
    git -C "${TARGET}" init --quiet
}

# Runs init from the init fixture with the given version and options.
run_init() {
    run_tool_from "${INIT_BASELINE}" init "${TARGET}" "$@"
}

LIBRARY_ON_GITHUB=(--name Sample --type library --forge github --repository-url https://github.com/example/Sample --target-frameworks 'net10.0;net8.0;net9.0')

# Lists the files of the target without .git, one per line, sorted.
target_files() {
    (cd "${TARGET}" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort)
}

expect_files() {
    local expected
    expected="$(printf '%s\n' "$@" | LC_ALL=C sort)"
    if [ "$(target_files)" != "${expected}" ]; then
        OUTPUT=$(diff <(echo "${expected}") <(target_files) || true)
        fail "unexpected list of files"
    fi
}

build_init_baseline

test_case "init: sets up a library on GitHub from templates, synced files and blocks"
new_empty_target
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_output "Initialized ${TARGET} with v1.0.0, profiles common, dotnet, dotnet-nuget, github:"
expect_output "Sample.snk: created; the strong-name key, never commit it"
expect_no_output "Skipped"
expect_file .repo-baseline.json '{' '  "version": "1.0.0",' '  "profiles": ["common", "dotnet", "dotnet-nuget", "github"],' \
    '  "inspection": {' '    "suppressedIds": []' '  }' '}'
expect_file AGENTS.md '# Sample' '' 'Run `dotnet test Sample.slnx`.' '' \
    '<!-- BEGIN repo-baseline: rules -->' '## Rules' '<!-- END repo-baseline: rules -->' '' \
    '<!-- BEGIN repo-baseline: code-style -->' '## Code style' '<!-- END repo-baseline: code-style -->'
expect_file .gitignore '# BEGIN repo-baseline: gitignore' '/tmp/' '# END repo-baseline: gitignore' '' '.idea/' 'Sample.snk'
expect_file README.md '# Sample' '' 'Source: https://github.com/example/Sample' 'Tool: 0.0.0-dev'
expect_file LICENSE "Copyright (c) ${YEAR} Holder"
expect_file .editorconfig '[*.cs]' "file_header_template = Copyright (c) ${YEAR} Holder.${NOTICE}"
expect_file Sample.slnx '<Solution>' '</Solution>'
expect_file Directory.Build.props '<Project>' '  <PropertyGroup>' '    <LatestTarget>net10.0</LatestTarget>' \
    '    <MainTargets>$(LatestTarget);net9.0;net8.0</MainTargets>' '    <TargetFrameworks>$(MainTargets)</TargetFrameworks>' \
    '  </PropertyGroup>' '</Project>'
expect_file src/Directory.Build.props '<Project>' '  <Import Project="$(MSBuildThisFileDirectory)../.repo-baseline/Packaging.props" />' \
    '  <PropertyGroup>' '    <Packable>true</Packable>' \
    '    <PackageProjectUrl>https://github.com/example/Sample</PackageProjectUrl>' '  </PropertyGroup>' '</Project>'
expect_file .github/review.md '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->'
expect_executable cleanup.sh
guids="$(grep -oE 'FileInjectedLayer/=[0-9A-F]{32}/' "${TARGET}/Sample.slnx.DotSettings" | sort -u | wc -l)"
[ "$(grep -c 'FileInjectedLayer/=[0-9A-F]\{32\}/' "${TARGET}/Sample.slnx.DotSettings")" -eq 2 ] && [ "${guids}" -eq 1 ] \
    || fail "expected one layer GUID of 32 uppercase hexadecimal digits in both injection entries"
[ "$(stat -c %s "${TARGET}/Sample.snk")" -eq 596 ] || fail "expected a 596-byte strong-name key"
[ "$(stat -c %a "${TARGET}/Sample.snk")" = 600 ] || fail "expected the key to be readable and writable only by its owner"
[ "$(head -c 1 "${TARGET}/Sample.snk" | od -An -tx1 | tr -d ' ')" = 07 ] || fail "expected a private key blob"
git -C "${TARGET}" check-ignore --quiet Sample.snk || fail "expected Git to ignore Sample.snk"
expect_no_output "RSA2"
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 0
KEY_TARGET="${TARGET}"

test_case "init: the strong-name key signs an assembly"
write "${WORK}/signing/Signed.csproj" '<Project Sdk="Microsoft.NET.Sdk">' '  <PropertyGroup>' '    <OutputType>Exe</OutputType>' \
    '    <TargetFramework>net10.0</TargetFramework>' '    <RollForward>Major</RollForward>' '    <SignAssembly>true</SignAssembly>' \
    "    <AssemblyOriginatorKeyFile>${KEY_TARGET}/Sample.snk</AssemblyOriginatorKeyFile>" '  </PropertyGroup>' '</Project>'
write "${WORK}/signing/Program.cs" 'System.Console.WriteLine($"token={System.Convert.ToHexString(typeof(Program).Assembly.GetName().GetPublicKeyToken() ?? [])}");'
set +e
OUTPUT=$(cd "${WORK}/signing" && dotnet run 2>&1)
STATUS=$?
set -e
expect_status 0
grep -qE '^token=[0-9A-F]{16}$' <<< "${OUTPUT}" || fail "expected a signed assembly with a public key token"

test_case "init: an application on a self-hosted GitLab with one target framework"
new_empty_target
run_init 1.0.0 --name Sample --type application --forge gitlab --repository-url https://gitlab.example.com:8443/group/Sample --target-frameworks net10.0
expect_status 0
expect_file .repo-baseline.json '{' '  "version": "1.0.0",' '  "profiles": ["common", "dotnet", "gitlab"],' \
    '  "inspection": {' '    "suppressedIds": []' '  }' '}'
expect_file Directory.Build.props '<Project>' '  <PropertyGroup>' '    <TargetFramework>net10.0</TargetFramework>' '  </PropertyGroup>' '</Project>'
expect_file src/Directory.Build.props '<Project>' '  <PropertyGroup>' '    <Packable>false</Packable>' '  </PropertyGroup>' \
    '  <ItemGroup>' '    <SourceLinkGitLabHost Include="gitlab.example.com:8443" />' '  </ItemGroup>' '</Project>'
expect_file .gitignore '# BEGIN repo-baseline: gitignore' '/tmp/' '# END repo-baseline: gitignore' '' '.idea/'
expect_no_file Sample.snk
expect_no_file .github/review.md
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 0

test_case "init: all four combinations of type and forge produce their files and pass check"
for type in application library; do
    for forge in github gitlab; do
        new_empty_target "-${type}-${forge}"
        url="https://${forge}.com/example/Sample"
        run_init 1.0.0 --name Sample --type "${type}" --forge "${forge}" --repository-url "${url}" --target-frameworks net10.0
        expect_status 0
        files=(./.editorconfig ./.gitignore ./.repo-baseline.json ./.repo-baseline/ReSharper.DotSettings ./.repo-baseline/Tests.props ./AGENTS.md
            ./CLAUDE.md ./Directory.Build.props ./Directory.Packages.props ./LICENSE ./README.md ./Sample.slnx ./Sample.slnx.DotSettings
            ./cleanup.sh ./nuget.config ./src/Directory.Build.props ./tests/Directory.Build.props)
        [ "${type}" = library ] && files+=(./.repo-baseline/Packaging.props ./Sample.snk)
        [ "${forge}" = github ] && files+=(./.github/review.md)
        expect_files "${files[@]}"
        grep -q SourceLinkGitLabHost "${TARGET}/src/Directory.Build.props" && fail "expected no SourceLinkGitLabHost for ${forge}.com"
        run_tool_from "${INIT_BASELINE}" check "${TARGET}"
        expect_status 0
    done
done

test_case "init: --private leaves out the LICENSE and the license notice"
new_empty_target
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --private
expect_status 0
expect_no_file LICENSE
expect_file .editorconfig '[*.cs]' "file_header_template = Copyright (c) ${YEAR} Holder."
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 0

test_case "init: skips and lists existing files; --force overwrites them, except the key"
new_empty_target
write "${TARGET}/README.md" 'Local readme.'
write "${TARGET}/CLAUDE.md" 'Local claude.'
write "${TARGET}/AGENTS.md" '# Local'
write "${TARGET}/.github/review.md" 'Local review.'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_output "Skipped existing files; --force overwrites them, except a strong-name key and names with several case variants:"
for skipped in README.md CLAUDE.md AGENTS.md .github/review.md; do
    grep -qx "  ${skipped}" <<< "${OUTPUT}" || fail "expected ${skipped} in the list of skipped files"
done
expect_output "Run sync to update the synced content and blocks of skipped files."
expect_file README.md 'Local readme.'
expect_file CLAUDE.md 'Local claude.'
expect_file AGENTS.md '# Local'
expect_file .github/review.md 'Local review.'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 2
expect_output "already has .repo-baseline.json. Use sync to update its synced content, or init --force to overwrite its files."
cp "${TARGET}/Sample.snk" "${WORK}/key-before"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 0
expect_output ".repo-baseline.json: overwritten"
expect_output ".github/review.md: blocks merged"
expect_output "Sample.snk: an existing strong-name key is never replaced"
expect_no_output "Run sync"
expect_file README.md '# Sample' '' 'Source: https://github.com/example/Sample' 'Tool: 0.0.0-dev'
expect_file CLAUDE.md 'Read AGENTS.md.'
expect_file .github/review.md '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->' '' 'Local review.'
cmp -s "${WORK}/key-before" "${TARGET}/Sample.snk" || fail "expected --force to keep the existing key"
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 0

test_case "init: a file whose name differs only in case is the existing file; --force renames it"
new_empty_target
write "${TARGET}/NuGet.config" '<configuration>local</configuration>'
write "${TARGET}/.github/Review.md" 'Local review.'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
for skipped in "nuget.config: exists as NuGet.config" ".github/review.md: exists as .github/Review.md"; do
    grep -qx "  ${skipped}" <<< "${OUTPUT}" || fail "expected '${skipped}' in the list of skipped files"
done
expect_no_file nuget.config
expect_no_file .github/review.md
expect_file NuGet.config '<configuration>local</configuration>'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 0
expect_output "nuget.config: overwritten, renamed from NuGet.config"
expect_output ".github/review.md: blocks merged, renamed from .github/Review.md"
expect_no_file NuGet.config
expect_no_file .github/Review.md
expect_file nuget.config '<configuration />'
expect_file .github/review.md '<!-- BEGIN repo-baseline: review -->' 'Review rules.' '<!-- END repo-baseline: review -->' '' 'Local review.'
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 0
# A file with exactly the name takes precedence over its case variants.
new_empty_target -exact
write "${TARGET}/nuget.config" '<configuration>exact</configuration>'
write "${TARGET}/NuGet.config" '<configuration>variant</configuration>'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
grep -qx "  nuget.config" <<< "${OUTPUT}" || fail "expected nuget.config in the list of skipped files"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 0
expect_output "nuget.config: overwritten"
expect_no_output "renamed from"
expect_file nuget.config '<configuration />'
expect_file NuGet.config '<configuration>variant</configuration>'
# Without a file of exactly the name, several case variants leave it unclear which one to replace.
new_empty_target -several
write "${TARGET}/NuGet.config" '<configuration>one</configuration>'
write "${TARGET}/NuGet.Config" '<configuration>two</configuration>'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
grep -qx "  nuget.config: exists as NuGet.Config and NuGet.config" <<< "${OUTPUT}" \
    || fail "expected both case variants in the list of skipped files"
rm "${TARGET}/.repo-baseline.json"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 2
expect_output "error: nuget.config: NuGet.Config and NuGet.config differ from it only in case, so it is unclear which one to replace"
expect_output "error: init wrote nothing because of the problems above."
expect_no_file .repo-baseline.json
expect_file NuGet.config '<configuration>one</configuration>'
expect_file NuGet.Config '<configuration>two</configuration>'
# A case variant is a write target, so it gets the same path checks.
new_empty_target -link
ln -s "${WORK}/elsewhere.config" "${TARGET}/NuGet.config"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 2
expect_output "error: NuGet.config: is a symbolic link; synced files must be regular files inside the repository"
expect_no_file .repo-baseline.json
# Problems in a case variant name the file that was read.
new_empty_target -markers
write "${TARGET}/.github/Review.md" '<!-- BEGIN repo-baseline: review -->'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 2
expect_output "error: .github/Review.md: block review: BEGIN marker on line 1 has no END marker"
# The key can only be added to .gitignore itself, which Git reads by its exact name.
new_empty_target -gitignore
write "${TARGET}/.GitIgnore" 'bin/'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 2
expect_output "error: .gitignore: exists as .GitIgnore, so Sample.snk cannot be added to it; rename it to .gitignore"
expect_no_file Sample.snk
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 0
expect_output ".gitignore: overwritten, renamed from .GitIgnore"
expect_no_file .GitIgnore
expect_file .gitignore '# BEGIN repo-baseline: gitignore' '/tmp/' '# END repo-baseline: gitignore' '' '.idea/' 'Sample.snk'
git -C "${TARGET}" check-ignore --quiet Sample.snk || fail "expected Git to ignore Sample.snk"

test_case "init: adds the key to an existing .gitignore once"
new_empty_target
printf 'bin/' > "${TARGET}/.gitignore"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_output ".gitignore: kept, Sample.snk added"
grep -qx "  .gitignore" <<< "${OUTPUT}" && fail "expected .gitignore not to be listed as skipped"
expect_file .gitignore 'bin/' 'Sample.snk'
git -C "${TARGET}" check-ignore --quiet Sample.snk || fail "expected Git to ignore Sample.snk"
new_empty_target -listed
write "${TARGET}/.gitignore" 'Sample.snk'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
grep -qx "  .gitignore" <<< "${OUTPUT}" || fail "expected .gitignore in the list of skipped files"
expect_file .gitignore 'Sample.snk'
# Git treats leading spaces as part of the pattern, so such a line does not ignore the key.
new_empty_target -indented
write "${TARGET}/.gitignore" '  Sample.snk'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_file .gitignore '  Sample.snk' 'Sample.snk'
new_empty_target -crlf
printf 'bin/\r\n' > "${TARGET}/.gitignore"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
cmp -s <(printf 'bin/\r\nSample.snk\r\n') "${TARGET}/.gitignore" || fail "expected the key line to keep the CRLF line endings of .gitignore"
# sync replaces block content, so a key line inside a block does not count.
new_empty_target -in-block
write "${TARGET}/.gitignore" '# BEGIN repo-baseline: gitignore' 'Sample.snk' '# END repo-baseline: gitignore'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_file .gitignore '# BEGIN repo-baseline: gitignore' 'Sample.snk' '# END repo-baseline: gitignore' 'Sample.snk'
# A later negation re-includes the key, so the key line is appended again as the last rule.
new_empty_target -negated
write "${TARGET}/.gitignore" 'Sample.snk' '!*.snk'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 0
expect_file .gitignore 'Sample.snk' '!*.snk' 'Sample.snk'
git -C "${TARGET}" check-ignore --quiet Sample.snk || fail "expected Git to ignore Sample.snk after a negation"

test_case "init: an existing .gitignore with malformed block markers is a problem, and nothing is written"
new_empty_target
printf '# BEGIN repo-baseline: gitignore\nobj/\n' > "${TARGET}/.gitignore"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 2
expect_output "error: .gitignore: block gitignore: BEGIN marker on line 1 has no END marker"
expect_output "error: init wrote nothing because of the problems above."
expect_no_file Sample.snk
expect_no_file .repo-baseline.json
expect_file .gitignore '# BEGIN repo-baseline: gitignore' 'obj/'
# --force replaces the file with its template, so the malformed markers no longer matter.
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --force
expect_status 0
expect_file .gitignore '# BEGIN repo-baseline: gitignore' '/tmp/' '# END repo-baseline: gitignore' '' '.idea/' 'Sample.snk'

test_case "init: a path problem writes nothing"
new_empty_target
ln -s "${WORK}/elsewhere.md" "${TARGET}/README.md"
mkdir -p "${TARGET}/Directory.Build.props"
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}"
expect_status 2
expect_output "error: README.md: is a symbolic link; synced files must be regular files inside the repository"
expect_output "error: Directory.Build.props: is a directory"
expect_output "error: init wrote nothing because of the problems above."
expect_no_file .repo-baseline.json
expect_no_file AGENTS.md
expect_no_file Sample.snk

test_case "init: invalid templates are source errors, and nothing is written"
new_empty_target
for case in \
    "unknown-placeholder|template common/templates/README.md: line 1: unknown placeholder {{Title}}." \
    "stray-braces|template common/templates/README.md: line 1: '{{' does not start a placeholder." \
    "path-placeholder|template common/templates/{{Year}}.md: {{Year}} is not allowed in a path; only {{Name}} is." \
    "latin1-template|template common/templates/README.md is not valid UTF-8." \
    "template-synced|template dotnet/templates/CLAUDE.md has the target path of a synced file of profile common." \
    "template-manifest|template common/templates/.repo-baseline.json has the target path of .repo-baseline.json, which init writes itself." \
    "template-key|template dotnet-nuget/templates/{{Name}}.snk has the target path of the strong-name key." \
    "template-case|README.md and readme.md differ only in case or Unicode normalization." \
    "template-markers|template common/templates/.gitignore: block gitignore: BEGIN marker on line 1 has no END marker" \
    "template-invalid-path|template dotnet/templates/docs. is not a valid target path as docs." \
    "gitignore-directory|.gitignore is a file, but .gitignore/rules needs it to be a directory."; do
    run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --ref "${case%%|*}"
    expect_status 2
    expect_output "error: ${case%%|*}: ${case#*|}"
done
expect_files

test_case "init: --ref reads another ref and still records the version"
new_empty_target
run_init 3.0.0 "${LIBRARY_ON_GITHUB[@]}" --ref main
expect_status 0
expect_output "with main, profiles"
grep -q '"version": "3.0.0",' "${TARGET}/.repo-baseline.json" || fail "expected version 3.0.0 in the manifest"
run_tool_from "${INIT_BASELINE}" check "${TARGET}" --ref main
expect_status 0
run_tool_from "${INIT_BASELINE}" check "${TARGET}"
expect_status 2
expect_output "tag v3.0.0 not found"

test_case "init: --force replaces a former synced file without a template with its blocks"
new_empty_target
write "${TARGET}/CLAUDE.md" "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Read AGENTS.md.'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --ref claude-block
expect_status 0
grep -qx "  CLAUDE.md" <<< "${OUTPUT}" || fail "expected CLAUDE.md in the list of skipped files"
expect_file CLAUDE.md "<!-- ${WHOLE_FILE_HEADER} -->" '' 'Read AGENTS.md.'
run_init 1.0.0 "${LIBRARY_ON_GITHUB[@]}" --ref claude-block --force
expect_status 0
expect_output "CLAUDE.md: replaced, it was a synced file"
expect_file CLAUDE.md '<!-- BEGIN repo-baseline: claude -->' 'Read AGENTS.md.' '<!-- END repo-baseline: claude -->'
run_tool_from "${INIT_BASELINE}" check "${TARGET}" --ref claude-block
expect_status 0

test_case "errors: init inputs are validated"
new_empty_target
url=https://github.com/example/Sample
for case in \
    "init needs the version to record in the manifest.|--name Sample --type library --forge github --repository-url ${url} --target-frameworks net10.0" \
    "init needs --name, --type, --forge, --repository-url, --target-frameworks.|1.0.0" \
    "'1Sample' is not a valid name; use dot-separated C# identifiers such as Chaos.Example.|1.0.0 --name 1Sample --type library --forge github --repository-url ${url} --target-frameworks net10.0" \
    "'Sample.' is not a valid name|1.0.0 --name Sample. --type library --forge github --repository-url ${url} --target-frameworks net10.0" \
    "'tool' is not a valid --type; use application or library.|1.0.0 --name Sample --type tool --forge github --repository-url ${url} --target-frameworks net10.0" \
    "'bitbucket' is not a valid --forge; use github or gitlab.|1.0.0 --name Sample --type library --forge bitbucket --repository-url ${url} --target-frameworks net10.0" \
    "'http://github.com/example/Sample' is not a valid --repository-url|1.0.0 --name Sample --type library --forge github --repository-url http://github.com/example/Sample --target-frameworks net10.0" \
    "'https://user:secret@github.com/example/Sample' is not a valid --repository-url|1.0.0 --name Sample --type library --forge github --repository-url https://user:secret@github.com/example/Sample --target-frameworks net10.0" \
    "'https://github.com/example/Sample?tab=1' is not a valid --repository-url|1.0.0 --name Sample --type library --forge github --repository-url https://github.com/example/Sample?tab=1 --target-frameworks net10.0" \
    "'https://github.com/example/a&b' is not a valid --repository-url|1.0.0 --name Sample --type library --forge github --repository-url https://github.com/example/a&b --target-frameworks net10.0" \
    "'https://GitHub.com/example/Sample' is not a valid --repository-url; write it in its normalized form, https://github.com/example/Sample.|1.0.0 --name Sample --type library --forge github --repository-url https://GitHub.com/example/Sample --target-frameworks net10.0" \
    "'net08.0' is not a valid target framework|1.0.0 --name Sample --type library --forge github --repository-url ${url} --target-frameworks net8.0;net08.0" \
    "'CON' is not a valid name; it cannot be used in file names on Windows.|1.0.0 --name CON --type library --forge github --repository-url ${url} --target-frameworks net10.0" \
    "--forge github needs a repository URL on github.com, not gitlab.com.|1.0.0 --name Sample --type library --forge github --repository-url https://gitlab.com/example/Sample --target-frameworks net10.0" \
    "--forge gitlab needs a repository URL on a GitLab host, not github.com.|1.0.0 --name Sample --type library --forge gitlab --repository-url ${url} --target-frameworks net10.0" \
    "'net10' is not a valid target framework|1.0.0 --name Sample --type library --forge github --repository-url ${url} --target-frameworks net10" \
    "'' is not a valid target framework|1.0.0 --name Sample --type library --forge github --repository-url ${url} --target-frameworks net10.0;" \
    "--target-frameworks lists a framework more than once.|1.0.0 --name Sample --type library --forge github --repository-url ${url} --target-frameworks net10.0;net10.0" \
    "--name is given more than once.|1.0.0 --name Sample --name Other --type library --forge github --repository-url ${url} --target-frameworks net10.0" \
    "--force is given more than once.|1.0.0 --force --force" \
    "--type needs a value.|1.0.0 --type" \
    "Unexpected argument 'extra'.|1.0.0 extra --name Sample --type library --forge github --repository-url ${url} --target-frameworks net10.0"; do
    # shellcheck disable=SC2086 # The arguments are split on purpose.
    run_init ${case#*|}
    expect_status 2
    expect_output "error: ${case%%|*}"
done
run_init 1.0.0 --name Sample --type library --forge github --repository-url $'https://github.com/example/Sample\nEVIL' --target-frameworks net10.0
expect_status 2
expect_output "is not a valid --repository-url"
run_tool_from "${INIT_BASELINE}" sync "${TARGET}" --private
expect_status 2
expect_output "Unknown option '--private'."
run_tool_from "${INIT_BASELINE}" sync "${TARGET}" --name
expect_status 2
expect_output "Unknown option '--name'."
run_tool_from "${INIT_BASELINE}" check "${TARGET}" --name Sample
expect_status 2
expect_output "Unknown option '--name'."
expect_files

# The real profiles of the working tree, committed to a fixture repository, so that templates are tested before they are committed.
REAL_BASELINE="${WORK}/real-baseline"
mkdir -p "${REAL_BASELINE}"
git -C "${REAL_BASELINE}" init --quiet --initial-branch=main
git -C "${REAL_BASELINE}" config user.email test@example.invalid
git -C "${REAL_BASELINE}" config user.name test
cp -R "${ROOT}/profiles" "${REAL_BASELINE}/profiles"
commit "${REAL_BASELINE}" "real profiles"

test_case "real profiles: init produces the files of docs/layout-dotnet.md for every type and forge, and check passes"
for type in application library; do
    for forge in github gitlab; do
        new_empty_target "-real-${type}-${forge}"
        run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type "${type}" --forge "${forge}" \
            --repository-url "https://${forge}.com/example/Sample.Project" --target-frameworks 'net10.0;net9.0'
        expect_status 0
        # Synced, block and created-once entries of the layout guide; described and optional entries are left out.
        files=(./.editorconfig ./.gitignore ./.repo-baseline.json ./.repo-baseline/Common.props ./.repo-baseline/ReSharper.DotSettings
            ./.repo-baseline/Tests.props ./AGENTS.md ./CLAUDE.md ./CODESTYLE.md ./Directory.Build.props ./Directory.Packages.props ./LICENSE
            ./README.md ./Sample.Project.slnx ./Sample.Project.slnx.DotSettings ./ai-plans/AGENTS.md ./cleanup_code.sh ./coverlet.xml
            ./dotnet-tools.json ./global.json ./inspect_code.sh ./nuget.config ./renovate.json ./src/AGENTS.md ./src/Directory.Build.props
            ./tests/AGENTS.md ./tests/Directory.Build.props)
        [ "${type}" = library ] && files+=(./.repo-baseline/Packaging.props ./Sample.Project.snk)
        [ "${forge}" = github ] && files+=(./.github/copilot-instructions.md)
        expect_files "${files[@]}"
        # -I skips binary files such as the random strong-name key, which can contain the bytes {{.
        if grep -rlIF '{{' "${TARGET}" --exclude-dir=.git > "${WORK}/unfilled"; then
            OUTPUT=$(cat "${WORK}/unfilled")
            fail "expected every placeholder to be filled in"
        fi
        grep -qF '"chaos.repobaseline": {' "${TARGET}/dotnet-tools.json" && grep -qF '"version": "0.0.0-dev",' "${TARGET}/dotnet-tools.json" \
            || fail "expected dotnet-tools.json to pin the tool at the version of the tool that ran init"
        run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
        expect_status 0
    done
done

test_case "real profiles: init keeps the global.json of the template for target frameworks that its SDK builds"
new_empty_target "-real-sdk-pin-older"
run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks 'net10.0;net9.0'
expect_status 0
expect_no_output "SDK "
cmp -s "${ROOT}/profiles/dotnet/templates/global.json" "${TARGET}/global.json" || fail "expected global.json to be identical to the template"

# The same profiles with a known SDK 10 pin in global.json, because Renovate keeps the pin of the real template current.
PINNED_BASELINE="${WORK}/pinned-baseline"
mkdir -p "${PINNED_BASELINE}"
git -C "${PINNED_BASELINE}" init --quiet --initial-branch=main
git -C "${PINNED_BASELINE}" config user.email test@example.invalid
git -C "${PINNED_BASELINE}" config user.name test
cp -R "${ROOT}/profiles" "${PINNED_BASELINE}/profiles"
write "${PINNED_BASELINE}/profiles/dotnet/templates/global.json" '{' '  "sdk": {' '    "version": "10.0.100",' '    "rollForward": "latestFeature",' \
    '    "allowPrerelease": false' '  }' '}'
commit "${PINNED_BASELINE}" "pinned SDK 10"

test_case "real profiles: init pins the first SDK of the highest target framework in global.json, and check and sync report nothing"
new_empty_target "-real-sdk-pin-newer"
run_tool_from "${PINNED_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks 'net9.0;net11.0;net10.0'
expect_status 0
expect_output "global.json: created, SDK 11.0.100 for net11.0"
expect_file global.json '{' '  "sdk": {' '    "version": "11.0.100",' '    "rollForward": "latestFeature",' '    "allowPrerelease": false' '  }' '}'
run_tool_from "${PINNED_BASELINE}" check "${TARGET}" --ref main
expect_status 0
expect_output "No findings"
run_tool_from "${PINNED_BASELINE}" sync "${TARGET}" --ref main
expect_status 0
expect_no_output "global.json"
expect_file global.json '{' '  "sdk": {' '    "version": "11.0.100",' '    "rollForward": "latestFeature",' '    "allowPrerelease": false' '  }' '}'

test_case "real profiles: CODESTYLE.md is the shared block and a local section, and a former synced CODESTYLE.md is replaced"
new_empty_target "-real-codestyle"
run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks net10.0
expect_status 0
mapfile -t shared < "${ROOT}/profiles/dotnet/blocks/codestyle.md"
local_section=$(sed -n '4,$p' "${ROOT}/profiles/dotnet/templates/CODESTYLE.md")
[[ "${local_section}" == "### Repository-Specific Rules"$'\n'* ]] || fail "expected the template's local section after the block markers"
mapfile -t local_lines <<< "${local_section}"
expect_file CODESTYLE.md '<!-- BEGIN repo-baseline: code-style -->' "${shared[@]}" '<!-- END repo-baseline: code-style -->' '' "${local_lines[@]}"
write "${TARGET}/CODESTYLE.md" '<!-- Managed by repo-baseline (https://github.com/chA0s-Chris/repo-baseline). Do not edit; change it there. -->' '' \
    "${shared[@]}"
run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
expect_status 1
expect_output "CODESTYLE.md: still the synced file of an earlier release; run sync to replace it with its blocks"
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref main
expect_status 0
expect_output "CODESTYLE.md: replaced, it was a synced file"
expect_file CODESTYLE.md '<!-- BEGIN repo-baseline: code-style -->' "${shared[@]}" '<!-- END repo-baseline: code-style -->'
run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
expect_status 0

test_case "real profiles: the ignore rules cover both the NUKE and the Fallout build directories"
new_empty_target "-real-build-ignores"
run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks net10.0
expect_status 0
for line in '.nuke/*' '!.nuke/parameters.json' '.fallout/*' '!.fallout/parameters.json'; do
    grep -qxF -- "${line}" "${TARGET}/.gitignore" || fail "expected .gitignore to contain ${line}"
done
for line in '- ./.nuke' '- ./.fallout'; do
    grep -qxF -- "${line}" "${TARGET}/.github/copilot-instructions.md" || fail "expected copilot-instructions.md to contain ${line}"
done
run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
expect_status 0

# Lists the managed blocks of the target's AGENTS.md in file order, on one line. A block counts only with both markers.
agents_blocks() {
    awk '/^<!-- BEGIN repo-baseline: .* -->$/ { id = $4 }
        /^<!-- END repo-baseline: .* -->$/ && $4 == id { print id; id = "" }' "${1:-${TARGET}/AGENTS.md}" | paste -sd ' '
}

expect_agents_blocks() {
    OUTPUT=$(agents_blocks "${@:2}")
    [ "${OUTPUT}" = "$1" ] || fail "expected the AGENTS.md blocks: $1"
}

# Expects the ignore rule inside the managed gitignore block and the guidance with its heading.
expect_issue_records_content() {
    grep -qxF '/.agent-work/' <(sed -n '/^# BEGIN repo-baseline: gitignore$/,/^# END repo-baseline: gitignore$/p' "${TARGET}/.gitignore") \
        || fail "expected the gitignore block to contain /.agent-work/"
    grep -A 1 -xF '<!-- BEGIN repo-baseline: issue-records -->' "${TARGET}/AGENTS.md" | grep -qxF '## Issue Records' \
        || fail "expected the issue-records block to start with its heading"
}

expect_ignored() {
    git -C "$1" check-ignore --quiet -- "$2" || fail "expected Git to ignore $2 in $1"
}

expect_clean_status() {
    OUTPUT=$(git -C "$1" status --porcelain --untracked-files=all)
    [ -z "${OUTPUT}" ] || fail "expected a clean status in $1"
}

test_case "real profiles: init ignores only the root .agent-work/, documents issue records and creates none"
new_empty_target "-real-issue-records"
run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks net10.0
expect_status 0
expect_issue_records_content
expect_agents_blocks 'implementation-rules issue-records code-style-and-inspections notes-from-agents'
# init always uses the template of dotnet, so the order in the template of common is compared directly.
expect_agents_blocks 'implementation-rules issue-records notes-from-agents' "${ROOT}/profiles/common/templates/AGENTS.md"
expect_no_file .agent-work
expect_no_file .git/agent-work
run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
expect_status 0
git -C "${TARGET}" config user.email test@example.invalid
git -C "${TARGET}" config user.name test
commit "${TARGET}" "initialized"
write "${TARGET}/.agent-work/0123-example/decisions.md" 'Decisions.'
write "${TARGET}/.agent-work/0123-example/work-log.md" 'Work log.'
write "${TARGET}/src/.agent-work/example.md" 'Example.'
write "${TARGET}/ai-plans/0123-example.md" 'Plan.'
expect_ignored "${TARGET}" .agent-work/0123-example/decisions.md
expect_ignored "${TARGET}" .agent-work/0123-example/work-log.md
OUTPUT=$(git -C "${TARGET}" status --porcelain --untracked-files=all)
[ "${OUTPUT}" = '?? ai-plans/0123-example.md'$'\n''?? src/.agent-work/example.md' ] \
    || fail "expected only the plan and the nested .agent-work/ to be untracked"

test_case "real profiles: linked worktrees reach the same issue records through ignored links"
new_empty_target "-real-issue-worktrees"
run_tool_from "${REAL_BASELINE}" init "${TARGET}" 1.0.0 --ref main --name Sample.Project --type application --forge github \
    --repository-url "https://github.com/example/Sample.Project" --target-frameworks net10.0
expect_status 0
git -C "${TARGET}" config user.email test@example.invalid
git -C "${TARGET}" config user.name test
commit "${TARGET}" "initialized"
# Outside the target, because a worktree inside it would show up in the status of the target.
git -C "${TARGET}" worktree add --quiet -b other "${TARGET}-linked"
common_directory=$(git -C "${TARGET}" rev-parse --path-format=absolute --git-common-dir)
OUTPUT=$(git -C "${TARGET}-linked" rev-parse --path-format=absolute --git-common-dir)
[ "${OUTPUT}" = "${common_directory}" ] || fail "expected both worktrees to have the common Git directory ${common_directory}"
write "${common_directory}/agent-work/example-history/decisions.md" 'Decisions.'
write "${common_directory}/agent-work/example-history/work-log.md" 'Work log.'
for worktree in "${TARGET}" "${TARGET}-linked"; do
    mkdir "${worktree}/.agent-work"
    ln -s "${common_directory}/agent-work/example-history" "${worktree}/.agent-work/0123-example"
    for record in decisions.md work-log.md; do
        cmp -s "${common_directory}/agent-work/example-history/${record}" "${worktree}/.agent-work/0123-example/${record}" \
            || fail "expected ${worktree} to reach ${record}"
    done
    # The link itself: git check-ignore refuses paths behind a symbolic link.
    expect_ignored "${worktree}" .agent-work/0123-example
    expect_clean_status "${worktree}"
done

# The profiles of an earlier release, without the ignore rule and the block.
git -C "${REAL_BASELINE}" switch --quiet -c before-issue-records
sed -i '/"id": "issue-records"/d' "${REAL_BASELINE}/profiles/common/profile.json"
rm "${REAL_BASELINE}/profiles/common/blocks/agents-issue-records.md"
sed -i '\#^/\.agent-work/$#d' "${REAL_BASELINE}/profiles/common/blocks/gitignore-core.gitignore"
commit "${REAL_BASELINE}" "before issue records"
git -C "${REAL_BASELINE}" switch --quiet main

test_case "real profiles: sync adds the issue records content to a repository with only common and keeps its records and local content"
new_target '["common"]'
write "${TARGET}/AGENTS.md" '# Root AGENTS.md' '' 'Local instructions.'
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref before-issue-records
expect_status 0
if grep -qxF '/.agent-work/' "${TARGET}/.gitignore"; then fail "expected no ignore rule from the earlier profiles"; fi
expect_agents_blocks 'implementation-rules notes-from-agents'
printf '%s\n' '' '## Local Section' '' 'More local instructions.' >> "${TARGET}/AGENTS.md"
agents_before=$(cat "${TARGET}/AGENTS.md")
printf '%s\n' '' '# Local patterns' '/.agent-work-local/' '.idea/' >> "${TARGET}/.gitignore"
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref main
expect_status 0
expect_no_file .agent-work
expect_no_file .git/agent-work
# Back to the earlier release, now with records, whose bytes must survive the update.
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref before-issue-records
expect_status 0
for records in .agent-work/0123-example .git/agent-work/example-history; do
    mkdir -p "${TARGET}/${records}"
    printf '\xef\xbb\xbfDecisions.\r\n' > "${TARGET}/${records}/decisions.md"
    printf 'Work log without a final newline \xff' > "${TARGET}/${records}/work-log.md"
done
records_before=$(cd "${TARGET}" && find .agent-work .git/agent-work -type f -exec sha256sum {} + | LC_ALL=C sort)
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref main
expect_status 0
expect_issue_records_content
mapfile -t guidance < "${ROOT}/profiles/common/blocks/agents-issue-records.md"
mapfile -t agents_lines <<< "${agents_before}"
# The block is appended to the unchanged earlier file, which ends with the local section.
expect_file AGENTS.md "${agents_lines[@]}" '' '<!-- BEGIN repo-baseline: issue-records -->' "${guidance[@]}" '<!-- END repo-baseline: issue-records -->'
OUTPUT=$(sed '1,/^# END repo-baseline: gitignore$/d' "${TARGET}/.gitignore")
[ "${OUTPUT}" = $'\n# Local patterns\n/.agent-work-local/\n.idea/' ] || fail "expected the local ignore patterns to stay as they are"
OUTPUT=$(cd "${TARGET}" && find .agent-work .git/agent-work -type f -exec sha256sum {} + | LC_ALL=C sort)
[ "${OUTPUT}" = "${records_before}" ] || fail "expected sync to keep the records byte for byte"
run_tool_from "${REAL_BASELINE}" check "${TARGET}" --ref main
expect_status 0
files_before=$(cd "${TARGET}" && find . -type f -exec sha256sum {} + | LC_ALL=C sort)
run_tool_from "${REAL_BASELINE}" sync "${TARGET}" --ref main
expect_status 0
expect_output "is up to date with"
OUTPUT=$(cd "${TARGET}" && find . -type f -exec sha256sum {} + | LC_ALL=C sort)
[ "${OUTPUT}" = "${files_before}" ] || fail "expected a second sync to change nothing"

echo
if [ "${FAILURES}" -eq 0 ]; then
    # A passing run leaves nothing behind. Every fixture is a Git repository, which IDEs pick up as a VCS root.
    cd "${ROOT}"
    rm -rf "${WORK}"
    echo "All ${TESTS} tests passed."
else
    echo "${FAILURES} check(s) failed in ${TESTS} tests. The test repositories are kept in ${WORK}."
    exit 1
fi
