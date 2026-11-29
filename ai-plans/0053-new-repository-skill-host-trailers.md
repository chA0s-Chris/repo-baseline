# The `new-repository` skill must not ask agents to add host trailers to the first commit

> Issue: [#53](https://github.com/chA0s-Chris/repo-baseline/issues/53)

## Rationale

Step 11 of the `new-repository` skill asks the agent to propose the first commit message and to show it "including any trailer that the host adds". An agent host can add attribution trailers such as `Co-Authored-By`, which some users do not want in their history. The wording makes adding a trailer part of the proposal, so a user who does not want one has to remove it while confirming the commit.

The skill should add no trailer of its own. It proposes a message without one and shows the user the message text it knows before the commit. Whether a trailer is added stays with the rules of the host and the user's own instructions. When a known rule changes the message at commit time and the final wording cannot be shown, the user is told so before confirming (see the cases in the third criterion).

## Acceptance Criteria

- [x] Step 11 of `plugins/repo-baseline/skills/new-repository/SKILL.md` no longer tells the agent to include or add a trailer. The phrase "including any trailer that the host adds" is gone, and the skill contains no instruction to add a `Co-Authored-By`, `Signed-off-by` or other trailer or attribution line.
- [x] Step 11 still requires the agent to show the commit message with the confirmation question, in the final wording whenever that wording is known (the other cases are in the next criterion), and to commit only after the user confirms. Its other content is unchanged: `git status --short`, the `.snk` check, the example message `chore: set up the repository with repo-baseline <release-version>`.
- [x] Step 11 states that the proposed message has no trailers of the skill's own, and defines what the user is shown before the commit. Checking the wording of step 11 against four cases gives these results:
  - A plain message with no applicable rule: the user sees the message as proposed, and the commit follows the confirmation.
  - A trailer that a host rule or user instruction requires and that is known before the commit: the user sees the message with that trailer, and the commit follows the confirmation.
  - A known rule that will change the message at commit time, where the final wording cannot be shown beforehand but the effect can be described: the question shows the available message and describes that effect, and the commit follows only after the user confirms that.
  - A known rule that will change the message at commit time, where even the effect cannot be described: the plain confirmation of the shown message is not enough. The question says that the final message cannot be shown, and the commit follows only after the user explicitly accepts that.

  In every case the commit follows only after the user's confirmation of what step 11 showed and said (the first two cases), of the described effect (the third case), or after the user's explicit acceptance that the final message cannot be shown (the fourth case). The fourth case is the only one in which the user accepts a final message that was neither shown nor described.
- [x] `version` in `plugins/repo-baseline/.claude-plugin/plugin.json` is raised from `0.1.0` to `0.1.1`, the patch version, as `AGENTS.md` requires for wording fixes.
- [x] `git diff` against the plan commit (the first commit on the branch, which adds only the plan file) shows changes only in step 11 of `SKILL.md` and in `plugin.json`, apart from the ticked checkboxes in this plan file. A search of `plugins/`, `docs/`, `README.md` and `AGENTS.md` for `trailer` and for `attribution` finds no other text that tells the agent to add a trailer or attribution line, and the resulting step 11 contains no such instruction whatever its wording.
- [x] `npx --yes --package @anthropic-ai/claude-code@2.1.332 -- claude plugin validate --strict .` and the same command with `plugins/repo-baseline` both pass.

## Technical Details

The issue offers two fixes: add host trailers only where the user's instructions allow them, or drop the reference and leave trailers to the host and the user. This plan takes the second one, for these reasons:

- The first fix keeps the skill responsible for a decision it cannot make reliably: whether the user's instructions rule out a trailer depends on instruction files and host settings that the skill does not read. A wrong guess brings back the symptom of the issue.
- The second fix needs no rule beyond what the host and the user already apply, and it cannot conflict with them.

The one requirement kept from the first fix is that the user confirms what will be committed. The skill cannot read how a host amends a message at commit time, so the wording is limited to what the agent knows before it commits: it shows the message it will commit, including any trailer that a known rule requires. When a known rule will still change the message at commit time and the final wording cannot be shown, the agent says so in the question, describes the effect if it can, and waits for the user's confirmation of that. If it cannot even describe the effect, it needs the user's explicit acceptance that the final message is unknown before it commits. This stays at the level of the prompt text. It needs no host integration, hook emulation or trial commit, and it is a statement about what is shown, not an instruction to add something. Keep the added sentences minimal and neutral.

The change is limited to step 11 in `plugins/repo-baseline/skills/new-repository/SKILL.md` (existing file, line 161 at the time of planning) and the plugin version in `plugins/repo-baseline/.claude-plugin/plugin.json` (existing file). The wording must stay plain, short sentences and must not name a specific host, product or trailer format as a requirement. A neutral mention of "attribution lines" or an example trailer is fine only to describe what the skill does not add. `.claude-plugin/marketplace.json` has no version and needs no change. Step 12 and the plan of issue 47 (`ai-plans/0047-add-an-agent-skill-that-creates-a-new.md`, historical) stay as they are.

The skill is prompt text, so no unit or script test covers it. The evidence is the diff of `SKILL.md`, the four-case reading of step 11, the searches above, and the local plugin validation. If the pinned package cannot be downloaded during implementation, the implementer reports that failure as it is. CI runs the same two commands in its existing `ci` job (`.github/workflows/ci.yml`), but that run is not a substitute for the local criterion. No profile content, tool code or release stream changes, so the .NET, script, tool and release test suites are not affected and need no run for this change.

PR/MR description must include:

- That the change affects only the `new-repository` skill text and the plugin version, which is raised to `0.1.1`, and that installed plugins pick it up through that version bump.
- Which of the two fixes from the issue the change takes, and why.

Verified by PR/MR checks:

- None. The existing `CI` workflow still runs on the PR, but nothing in this plan depends on a result that can only be produced there.
