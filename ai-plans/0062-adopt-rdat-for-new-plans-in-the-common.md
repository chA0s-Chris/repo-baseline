# Adopt RDAT for new plans in the common ai-plans instructions

> Issue: [#62](https://github.com/chA0s-Chris/repo-baseline/issues/62)

## Rationale

The synced `ai-plans/AGENTS.md` requires exactly three sections in every plan. Design decisions are therefore spread over Technical Details, and a reviewer has to work out which acceptance criterion verifies which decision. It also overrides tooling that defaults to [RDAT](https://kenny-codes.net/docs/guided-coding/plan-structures/#rdat): Rationale, Decisions, Acceptance Criteria, Technical Details.

New plans should use RDAT with decision IDs that criteria cite. Existing plans stay as they are.

## Acceptance Criteria

- [ ] `profiles/common/files/ai-plans/AGENTS.md` and `ai-plans/AGENTS.md` require the four RDAT sections, in order, for new plans and follow-ups, and preserve existing formats unless the project or user explicitly requires migration. Both have version 1.2, match the agreed text defined in Technical Details, and differ only in the ownership header of the managed file.
- [ ] The naming and sequencing paragraph, which stays forge-neutral (AGT-2), and the section on plan deviation files are unchanged in both files. The new text adds or changes no rule about approving, freezing or committing plans. Existing plans and deviation records are unchanged.
- [ ] The instructions distinguish binding requirements from engineering choices. Criteria for behavior and its tests cite decision IDs, every numbered decision is covered by meaning, behavior changes need automated coverage, and a necessary general check may stand without an ID. They forbid inventing decisions.
- [ ] A retired decision ID is never reused: a single Markdown comment below `## Decisions` keeps the highest allocated ID across sessions, so that the next decision after a retired D3 is D4, and is removed once a visible ID preserves the allocation.
- [ ] `Verified by PR/MR checks:` and `PR/MR description must include:` are the default labels. Explicit project overrides apply from drafting through publication, and ambiguous mappings are clarified first.
- [ ] Whatever is feasible is verified on the branch. Hosted evidence belongs to the current head of the owning PR/MR, and for a synthetic merge also to the reviewed target revision. Description items cover only requirements about the description.
- [ ] Stacks share decision IDs, group criteria by layer, list exact branches in dependency order, and give each criterion and PR/MR item one owning layer.
- [ ] Remaining assumptions are noted beside the affected decision and deferred questions in Technical Details. Length limits are soft ceilings without minimums that never justify padding, splitting or rejecting a plan. Creating follow-up issues needs explicit authorization.
- [ ] `docs/decisions.md` has a new confirmed entry AGT-3 that records RDAT for new plans, the preserved existing formats and the reason.
- [ ] The implementer sets up a disposable repository from the profiles of the branch's base commit, adds a three-section plan, commits, and syncs the profiles with only this change on top of that base. The only managed content that changes is `ai-plans/AGENTS.md`, the added plan is unchanged, and `check` passes.

## Technical Details

- The agreed text of both instruction files is the result of applying `repo-baseline-rdat.patch` from the issue to `2dfa26a2621c86fc374122ee1a309a0883ff73e7`, plus one sentence that the patch lacks. `Never invent a decision, for example to justify such a check.` follows `A necessary general check with no specific decision may omit IDs.`
- AGT-3 summarizes the decision and refers to `ai-plans/AGENTS.md` for the rules, so that each rule keeps one source.
- `--checkout` reads profiles from Git objects, so uncommitted edits are invisible to `sync`. Verify them from a temporary clone in which the changed files are committed, with `init … --checkout <clone> --ref <base>`, where the base is `2dfa26a` at planning time, and then `sync` and `check` with `--checkout <clone> --ref <commit>`.
- Only instructions and documentation change, not the tool, so no new automated test is needed. The existing suites keep covering `sync` and `check`.
- Repositories receive the new instructions when they sync to a profile release that contains this change. Releasing is not part of this plan.
- This plan follows the three-section format that is in force until the change is merged.
