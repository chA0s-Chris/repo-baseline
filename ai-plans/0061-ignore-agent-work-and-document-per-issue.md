# Ignore .agent-work/ and document per-issue decision records and work logs

> Issue: [#61](https://github.com/chA0s-Chris/repo-baseline/issues/61)

## Rationale

When work on an issue resumes in a new session or worktree, the next contributor needs to know what happened, where work stopped and why engineering decisions were made. Workflows keep such notes as private local records, but the common profile neither ignores their place in the checkout nor tells agents how to find and use them. Every repository with the `common` profile should get both through its managed blocks.

## Decisions

D1, D3–D7 and D9 are requirements of the issue. D2 and the parts of D4 and D8 marked as choices are engineering choices.

- **D1** — The `gitignore` block of `common` ignores `/.agent-work/`. The pattern is anchored to the repository root, so directories of the same name elsewhere stay visible.
- **D2** — Choice: the guidance is a new managed block `issue-records` in `AGENTS.md`, with its own heading, because extending `implementation-rules` would mix it with the rules for plans. Both root `AGENTS.md` templates (`common` and `dotnet`) have its markers directly after `implementation-rules`. `sync` appends it to an existing `AGENTS.md`, and the repository may move it.
- **D3** — The guidance describes three storage modes with one history per issue. The default is `agent-work/` in the common Git directory, which workflows resolve with `git rev-parse --path-format=absolute --git-common-dir`, so that linked worktrees share it. The others are checkout-local storage in `.agent-work/` and an optional central root with a separate directory per repository.
- **D4** — A history belongs to a stable repository and issue identity, including host and project where needed. Both record files (`decisions.md` and `work-log.md`) contain it, and workflows verify it before resuming or curating material for publication. A changed issue title or a frozen plan starts no new history; the plan name without extension and freeze timestamp is only a readable label. Choices: a workflow therefore looks for a history with the same recorded identity before it creates one, and the wording is forge-neutral, as in AGT-2.
- **D5** — `.agent-work/` is a real directory with one entry per issue worked on in that checkout: a symbolic link to shared records, which workflows create only when authorized and supported, or a real directory for checkout-local storage. Workflows verify that the entries are ignored and untracked, verify link targets before reuse, and preserve existing records and unrelated links. Private reports and handoffs always link the files directly, which is also the fallback when links are unsupported or the name is taken.
- **D6** — `decisions.md` holds significant choices with rationale and consequences and separates human requirements from engineering choices. `work-log.md` holds timestamped milestones by workflow phase, including checks, pauses, decisions and resumptions, without transcripts or secrets. Records are created only as needed, are checked against the current requirements, plan and implementation on resume, and grant no permission. The existing rules for unrelated observations and follow-up issues still apply. The maintainer decides on retention, deletion and archiving, and private details stay out of version control and published descriptions.
- **D7** — The tool does not change. It creates no links or placeholders and never creates, reads, publishes or removes records; that is up to the consuming workflow.
- **D8** — `docs/layout-dotnet.md` describes the same rules. Choice: `docs/decisions.md` gets the entry AGT-4 with the status Confirmed. It summarizes only what the issue requires (the anchored ignore rule, shared storage by default with identity checks, and a tool that stays out of it) and refers to the block for the rules.
- **D9** — `sync` preserves existing records and all local content outside the managed blocks, and repeating it changes nothing.

## Acceptance Criteria

- [ ] A repository that `init` creates from the real profiles contains the ignore rule and the `issue-records` block with its heading, directly after `implementation-rules`, and `check` passes. The root template of `common` has the markers in the same place. (D1, D2)
- [ ] An existing repository that selects only `common` and lacks the new content gets the ignore rule in its `gitignore` block and the `issue-records` block at the end of `AGENTS.md` through `sync`, and `check` passes. A second `sync` changes nothing. (D1, D2, D9)
- [ ] Syncing such an existing repository leaves records in `.agent-work/` and in `agent-work/` of the Git directory unchanged byte for byte, and keeps the text of unrelated ignore patterns and repository-specific agent instructions. (D7, D9)
- [ ] In an initialized repository, Git ignores `.agent-work/0123-example/decisions.md` and `.agent-work/0123-example/work-log.md`, while `src/.agent-work/example.md` and `ai-plans/0123-example.md` show up as untracked. (D1)
- [ ] In two linked worktrees, `git rev-parse --path-format=absolute --git-common-dir` prints the same directory, and a link `.agent-work/0123-example` in each reaches the same records below its `agent-work/`. Git ignores the link entry itself, and the status of both worktrees is clean. (D1, D3, D5)
- [ ] Neither `init` nor `sync` creates `.agent-work/` in the checkout or `agent-work/` in the Git directory. `src/RepoBaseline/` is unchanged. (D7)
- [ ] The implementer compares the block and the layout guide with D3–D6 and with the proposed change in the issue, rule by rule. Both state every rule, including the direct-link fallback, and nothing contradicts. (D3, D4, D5, D6, D8)
- [ ] The layout guide lists `.agent-work/` in its overview and under the ignored directories, and names the new block for `AGENTS.md`. `docs/decisions.md` has the entry AGT-4 as D8 describes it. (D1, D2, D8)

## Technical Details

- New: the fragment `profiles/common/blocks/agents-issue-records.md` with the heading `## Issue Records`, and its entry in `profiles/common/profile.json` with `"position": "end"` after `implementation-rules`.
- `init` uses the `AGENTS.md` template of `dotnet`, which replaces the one of `common`. A template without the markers is no error: the block is then appended, and `check` ignores block positions. The tests therefore check the order explicitly.
- The first six criteria are automated as "real profiles" cases in `tests/tool/run.sh`, except that the diff shows that `src/RepoBaseline/` is unchanged. An existing repository can be simulated by removing the new rule and block from a synced one that selects only `common`.
- `/.agent-work/` matches only a directory. A symbolic link at the root itself would not be ignored, which is why D5 requires a real directory.
- `git check-ignore` refuses paths behind a symbolic link, so for shared records the link entry is checked, not the files it leads to.
- Releasing is not part of this plan.
