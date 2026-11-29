#!/bin/bash
# Tests for the Git commands with which step 3 of the new-repository skill decides whether an existing Git
# repository is an acceptable target: HEAD names no commit, no branch or tag exists, and the index is empty.
#
# The skill is prompt text, so the script reads the three probe commands from the SKILL.md instead of keeping its own
# copy, substitutes the path of a throwaway repository under tmp/ for <target>, and runs them as written. It tests
# the Git commands, not a skill run. It needs bash and Git, and no network access.
#
# Usage: bash tests/plugin/run.sh [path-to-SKILL.md]
#
# The optional path selects another SKILL.md to read, for example an older revision of the skill.
set -euo pipefail

# Throwaway repositories must not depend on the user's or system's Git configuration,
# such as commit signing or hooks.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SKILL="${1:-${ROOT}/plugins/repo-baseline/skills/new-repository/SKILL.md}"
WORK="${ROOT}/tmp/plugin-tests"

FAILURES=0
TESTS=0

die() {
    echo "ERROR: $1" >&2
    exit 2
}

fail() {
    echo "  FAIL: $1"
    FAILURES=$((FAILURES + 1))
}

test_case() {
    TESTS=$((TESTS + 1))
    echo "$1"
}

[ -f "${SKILL}" ] || die "no SKILL.md at ${SKILL}"

# The bullet of step 3 that describes the third accepted target: a Git repository whose only entry is .git.
BULLET_PREFIX='- a Git repository rooted exactly at the target'
bullet=$(grep -F -- "${BULLET_PREFIX}" "${SKILL}" || true)
[ -n "${bullet}" ] || die "step 3 has no bullet that starts with: ${BULLET_PREFIX}"
[ "$(wc -l <<< "${bullet}")" -eq 1 ] || die "step 3 has more than one bullet that starts with: ${BULLET_PREFIX}"

# The bullet holds four commands that start with `git -C <target>`. The rooting check, rev-parse --show-toplevel, is
# not tested, because no fixture varies it. The other three are picked by their subcommand, exactly one each.
commands=$(grep -o '`git -C <target> [^`]*`' <<< "${bullet}" | tr -d '`' || true)

# Prints the one command that contains the given subcommand text, and stops the script when there is not exactly one.
pick() {
    local matches count
    matches=$(grep -F -- "git -C <target> $1" <<< "${commands}" || true)
    count=$(grep -c . <<< "${matches}" || true)
    [ "${count}" -eq 1 ] || die "step 3 has ${count} commands for '$1', expected exactly one"
    echo "${matches}"
}

HEAD_PROBE=$(pick 'rev-parse -q --verify HEAD')
REFS_PROBE=$(pick 'for-each-ref')
FILES_PROBE=$(pick 'ls-files')

echo "Probes read from ${SKILL}:"
printf '  %s\n' "${HEAD_PROBE}" "${REFS_PROBE}" "${FILES_PROBE}"

# Runs a probe command as written, with <target> replaced by the repository. Sets STATUS and OUTPUT.
STATUS=0
OUTPUT=""
probe() {
    local command="$1" repository="$2" word
    local -a words=()
    # The command is split on spaces; no word of the probes needs quoting.
    read -r -a words <<< "${command}"
    for i in "${!words[@]}"; do
        word="${words[$i]}"
        [ "${word}" = '<target>' ] && words[i]="${repository}"
    done
    set +e
    OUTPUT=$("${words[@]}" 2>&1)
    STATUS=$?
    set -e
}

# Creates a repository with the unborn branch main and no commit.
new_repository() {
    local repository="${WORK}/$1"
    mkdir -p "${repository}"
    git -C "${repository}" init -q -b main
    echo "${repository}"
}

# Creates a commit on the empty tree without moving HEAD, and prints its ID.
make_commit() {
    local tree
    tree=$(git -C "$1" mktree < /dev/null)
    git -C "$1" commit-tree "${tree}" -m 'A commit that no branch holds'
}

# Applies the probes to a repository and checks them against the expected result. A repository is accepted when HEAD
# names no commit, no branch or tag exists and the index is empty.
# Arguments: case name, repository, expected decision (accepted or refused).
expect_decision() {
    local name="$1" repository="$2" expected="$3" accepted=yes
    local head_output refs_output files_output

    probe "${HEAD_PROBE}" "${repository}"
    [ "${STATUS}" -ne 0 ] || { fail "${name}: HEAD names a commit"; accepted=no; }
    head_output="${OUTPUT}"

    probe "${REFS_PROBE}" "${repository}"
    refs_output="${OUTPUT}"
    [ -z "${refs_output}" ] || accepted=no

    probe "${FILES_PROBE}" "${repository}"
    files_output="${OUTPUT}"
    [ -z "${files_output}" ] || { fail "${name}: the index is not empty: ${files_output}"; accepted=no; }

    [ -z "${head_output}" ] || fail "${name}: the HEAD check printed: ${head_output}"
    if [ "${expected}" = accepted ]; then
        [ "${accepted}" = yes ] || fail "${name}: the repository is refused, but must be accepted; for-each-ref printed: ${refs_output:-nothing}"
    else
        [ "${accepted}" = no ] || fail "${name}: the repository is accepted, but must be refused"
        [ -n "${refs_output}" ] || fail "${name}: for-each-ref printed nothing, but must print the branch or tag"
    fi
}

rm -rf "${WORK}"
mkdir -p "${WORK}"

test_case "Host ref only: a ref outside refs/heads and refs/tags that points to a commit does not refuse the repository"
repository=$(new_repository host-ref-only)
commit=$(make_commit "${repository}")
git -C "${repository}" update-ref refs/example-host/checkpoints/1 "${commit}"
expect_decision "host ref only" "${repository}" accepted

test_case "Tag: a tag refuses the repository"
repository=$(new_repository tag)
commit=$(make_commit "${repository}")
git -C "${repository}" update-ref refs/example-host/checkpoints/1 "${commit}"
git -C "${repository}" update-ref refs/tags/v1 "${commit}"
expect_decision "tag" "${repository}" refused

test_case "Branch: a branch other than the unborn one that HEAD names refuses the repository"
repository=$(new_repository branch)
commit=$(make_commit "${repository}")
git -C "${repository}" update-ref refs/example-host/checkpoints/1 "${commit}"
git -C "${repository}" update-ref refs/heads/other "${commit}"
expect_decision "branch" "${repository}" refused

echo
if [ "${FAILURES}" -eq 0 ]; then
    # A passing run leaves nothing behind. The fixtures are Git repositories, which IDEs pick up as VCS roots.
    cd "${ROOT}"
    rm -rf "${WORK}"
    echo "All ${TESTS} tests passed."
else
    echo "${FAILURES} check(s) failed in ${TESTS} tests. The test repositories are kept in ${WORK}."
    exit 1
fi
