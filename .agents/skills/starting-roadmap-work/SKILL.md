---
name: starting-roadmap-work
description: Picks up and finishes OpenSky roadmap work on GitHub - how milestones map to
  Mn, choosing the next issue, writing an issue body, one branch and one PR per issue,
  labels, assigning an issue, the draft PR flow, verifying in the same session, and
  closing a milestone. Use when choosing what to work on, filing or
  editing an issue, starting or closing an issue, or finishing a milestone.
---

# Starting roadmap work

Open work lives in GitHub issues and milestones. There is no roadmap file in the repo, so a
fresh session starts from `gh`, not from a doc.

## How the roadmap maps to GitHub

- GitHub milestone `#n` is OpenSky milestone `Mn`. The milestone description says what
  belongs in the milestone: its scope, spec references, and legal notes. It names no
  dates, issue or PR numbers, item numbers, outcomes, or status, because those go stale
  and the issue list and merged PRs already show them.
- Each issue is one numbered roadmap item, such as `9.1.2 .xwm framing parser`, and carries
  its own acceptance gate.
- Every open issue belongs to a milestone, because the milestone list is how work is
  chosen: an issue without one is never picked up. Pass `--milestone` to `gh issue create`,
  and pick the milestone whose description covers that issue's own area, not the milestone
  of the task that found it: a damage rule found during an audio task goes in the gameplay
  milestone. When that milestone is closed,
  reopen it. `gh issue list --search "no:milestone"` must print nothing.
- Labels: each issue has one type, `bug`, `enhancement`, `performance`, or
  `documentation`. Add `gap` when the issue describes a difference from Skyrim, so
  `gh issue list --label gap` lists all of them. Area labels: `format-parser`, `app-ui`,
  `tooling`, `release`, `code-health`. Plan labels: `roadmap`, `acceptance-gate`.
- The `OpenSky roadmap` project board
  (<https://github.com/users/jjgroenendijk/projects/7>) is a view across milestones. It is
  not the source of truth. Live branch and PR state comes from `gh pr list` and `git log`.

## Choosing the next item

1. List the milestone: `gh issue list --milestone "M9 - audio"`.
2. Take the lowest open item by its roadmap number (`9.1.2` before `9.1.3`), not by issue
   number. Issues inserted later get higher numbers than the items around them.
   Skip an item that has an assignee or an open PR (`gh pr list --state open`): another
   session is working on it.
3. Read the issue body. Its acceptance gate is what "done" means.

To find gaps no issue names yet, run `make rank-gaps` (`docs/tools/gaps.md`). It ranks what the
install's data uses and the engine does not do, such as unbound Papyrus natives or perk entry
points no code reads, with how much of each area is done.

## Writing an issue body

An issue states intent: what must be true afterwards, why, and how to know it is done. Code
changes faster than issues are worked, and a refactor makes a named file or line wrong. A
wrong location misleads the agent that picks the issue up, so that agent finds the current
code itself.

- Keep: the goal and its reason; an acceptance gate written as observable behavior; spec
  and format references (`docs/formats/` pages, UESP, xEdit); game behavior, with a link to
  the `docs/` page and section that holds it (a GitHub URL on `main`), the one path an issue
  names; legal notes;
  links to other issues and milestones; measurements, with the numbers and how they were
  taken written out.
- Leave out: file paths, line numbers, type or function names used to say where a change
  goes, pasted code of the current implementation, and step-by-step plans tied to the
  current code structure.
- Leave out anything on one machine: a `.logs/` run directory, a capture file, or a
  worktree. A reader on another machine cannot open it, and `make prune` deletes it. Write
  what was seen or measured into the issue instead.
- A record, format, or feature named as the subject is fine, such as "the `.xwm` framing
  parser" or "`XLOC` lock data".

## Editing an issue

- When a merged change finishes part of an issue, delete that part from the body and fix the
  title and the gate to match. Do not tick it or add a done note. This edit needs no ask.
- When issues are merged, rewrite the kept issue as if it were new, with no "merged from" or
  "moved to" lines. The link goes in the closing comment of the closed issue.

## Working an item

1. Assign the issue to yourself before any other step:
   `gh issue edit NNN --add-assignee @me`. The assignee shows other sessions that someone
   works on it.
2. Branch from `origin/main`, make the first atomic commit, push it, and open a draft PR:
   `gh pr create --draft`. The PR body closes the issue with `Closes #NNN`. CI runs the
   whole unit plan on every push, so the draft collects test results while the work goes on.
3. Push each further atomic commit to the draft PR as it is done.
4. When the acceptance gate is met and verified, mark the PR ready:
   `gh pr ready <pr>`.

Several issues at once run in phases across all of them: first every clean-room read, then
one docs-only commit with every behaviour, then all the code, then one build and test run.
They land in one branch and one PR, with one commit per issue.

## Verification in the same session

Each gate is checked in the session that does the work, before the PR merges, slow checks
included: a live game run, a benchmark before and after, or a reference-game comparison.
Never park a check in a separate issue for a later batch. Such an issue grows into a long
list nobody runs, and the session that knew the change is gone.

1. Run the check once the code is done, and write the result in the PR body.
2. A check that cannot run in this session, such as one blocked by a missing tool or a
   broken reference game, keeps the issue open. Say in the PR and the issue what blocked it.
3. A check that fails is fixed in the same PR, or opens a new issue with the result.

- One branch and one PR per issue.
- A new check that fails across the tree lands in slices, each its own PR: first the check as
  a report that prints its count and fails nothing, then the fixes, one module or layer per
  PR, then the gate, once the count on `main` is zero. One PR that adds the gate and fixes
  the whole tree failed CI again and again: one such PR took 13.5 hours and 8 CI runs, 7 of
  them failed, because each fix exposed the next finding only in CI.
- Load the skill for the kind of work: `implementing-format-parsers`,
  `driving-the-running-game`, `testing-and-verifying`, and `committing-and-landing-work` to land it.
- Scope changes are issue edits, not doc edits.
- A gap found in the area the task touches, such as a missing shader term or record field,
  goes in this PR, after a check of that area for more gaps (root `AGENTS.md`).
- Every issue you file during the task, a bug outside the task's area included, is fixed in
  this PR, in its own commit with `Closes #N`. Filing is not a way to defer work. Plan the
  fix before you file it. Leave it out only when the user sends it to another session.
- An acceptance gate can depend on a whole subsystem that does not exist yet, such as a
  ragdoll on a living actor for a knockdown, while no open issue tracks it. Search the
  open issues first. If none matches, file one for the missing subsystem (`gap` label,
  `Refs` to the item that needs it), then ask the user whether to build it in this PR or
  leave it for later. An untracked prerequisite is lost once this item closes.
- A performance idea becomes a new issue too, one issue per idea. The title states the
  win; the body states why it can be faster. No measurement is needed to file it. Do not
  make the change in this PR.
- An idea for a cleaner design found during a refactor goes in one follow-up issue for the
  whole task, not in the PR. File it at the first idea and add each later idea at once.

## Finishing a milestone

- Every merged PR is assigned to the milestone it landed under. A closed milestone keeps
  that record: `gh pr list --state merged --milestone "M4 - walkable world"` shows how it
  was built.
- The closing PR carries the acceptance record in the format of
  `docs/tools/acceptance-record.md`.
- Record the outcome in the closing PR, not in the milestone description, then close the
  milestone. Project history lives in git, merged PRs, and closed issues, never in `docs/`.
