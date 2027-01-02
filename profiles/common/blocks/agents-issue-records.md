## Issue Records

A workflow that works on an issue can keep private records for the next contributor: what happened, where work stopped and why decisions were made. Create them only as needed. Every issue has one history with up to two files:

- `decisions.md` records significant choices with their rationale and consequences. It separates explicit human requirements from engineering choices.
- `work-log.md` records timestamped milestones by workflow phase, including checks, pauses, decisions and resumptions. Leave out session transcripts and secrets.

The workflow stores the histories in one of three places:

- **Repository-wide** (default): under `agent-work/` in the common Git directory, which all linked worktrees share. Resolve that directory with `git rev-parse --path-format=absolute --git-common-dir`.
- **Checkout-local**: in `.agent-work/` at the root of the checkout.
- **Central** (optional): under a configured root directory, with a separate directory per repository.

Follow these rules for all of them:

- A history belongs to a repository and an issue, including host and project where needed, not to an issue title or a plan name. Record both identities in each file, and verify them before you resume work or curate material for publication. Look for a history with the same identities before you create one; a changed title or a frozen plan never starts another.
- `.agent-work/` at the root of the checkout is ignored by Git and must be a real directory, not a symbolic link. It has one entry per issue worked on in that checkout, labeled with the plan name without extension and freeze timestamp, such as `.agent-work/0123-example/`. For repository-wide and central storage, the entry is a symbolic link to the history; create it only when this is authorized and supported. For checkout-local storage, the entry is a real directory with the files.
- Verify that the paths in the checkout are ignored and untracked. For a symbolic link, check the entry itself, because Git does not look behind it. Verify the target of an existing link before you reuse it, and preserve existing records and unrelated links.
- Link the files directly in private progress reports and handoffs. When symbolic links are not supported or the name of the entry is taken, use only these direct links.
- When you resume work, check the records against the current requirements, plan and implementation. Records never grant permission, and the rules for unrelated observations and follow-up issues still apply.
- Keep the records and their private details out of version control and published descriptions. Leave retention, deletion and archiving to the maintainer.
