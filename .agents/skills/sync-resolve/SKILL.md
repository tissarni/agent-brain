---
name: sync-resolve
description: Resolve a merge conflict in the shared projects clone, with the person deciding every collision, then push. Use when user says "sync resolve", "resolve the sync conflict", "the hook says merge conflict", "shared projects conflict".
---

Arguments: `[unattended]`. In every command below, `02-projects` is the projects folder and
`<main>` a main project's folder name in it. Every git command names the clone with
`git -C 02-projects`, never a `cd`: the brain's own repository sits one level up, and a command
run there resolves the wrong merge.

## Why this exists
When two people change the same lines of a note, the Stop hook aborts the merge, keeps your
commit unpushed and says `run /sync-resolve`. You arbitrate with the agent, here. Three
failures this skill is built against: a write run **outside a merge** (it commits a deletion
and merges nothing); **one person's text silently replaced** by another's (these notes are
what agents read as truth); a **conflict marker committed**.

Hard rules: never `git checkout --ours`/`--theirs`, `-X ours`/`-X theirs`, `git reset --hard`
(except on an `_index.md`); never a rebase; never a force push; write nothing before the
person says yes. The way back is `git merge --abort`, run as `git -C 02-projects merge --abort`: offer it at every question.

**The merge check**, run before every write, `git add` and commit below:
`git -C 02-projects rev-parse -q --verify MERGE_HEAD` must print a sha. Nothing printed: stop
and write nothing.

## Steps

1. **Gate.** Refuse, changing nothing, when any holds:
   - `sed -n 's/^PROJECTS_REMOTE=//p' ./brain.env | head -1 | tr -d '\r'` prints nothing;
   - `test -e 02-projects/.git` fails;
   - the argument is `unattended`, or nobody can answer a question: this skill arbitrates
     between two people's text. Print the manual steps (steps 2 to 7, by hand) and stop.
2. **Start or find the merge.** If `MERGE_HEAD` exists (merge check), continue at step 3.
   Otherwise: `git -C 02-projects status --porcelain` prints something → report it and stop
   (the hook commits only at turn end). Else note the commit the clone is on,
   `git -C 02-projects rev-parse HEAD`, as `BEFORE`: note the sha, as with `OURS`, and note it
   before the pull, because the hook run at step 7 pulls again and resets `ORIG_HEAD`. Then run
   `git -C 02-projects pull --no-rebase --ff --no-edit`. Clean → go to step 7, then step 8,
   then stop. Failed with no `MERGE_HEAD` → report git's message and stop. A conflict leaves
   `MERGE_HEAD`: only now does anything get resolved.
3. **List.** `git -C 02-projects diff --name-only --diff-filter=U`. Split off the `_index.md`
   files (step 5). The rest are notes: one at a time, step 4.
4. **Each conflicted note.** Merge check first. Show both sides with their author and the
   commit subject that wrote them (`git -C 02-projects log -1 --format='%an (%h, %s)' HEAD -- <file>`,
   and the same with `MERGE_HEAD`). Propose the merged text with **both kept**, each side
   under a plain label line, `**alice (<short sha>, <subject>):**` then her text, then
   `**bob (<short sha>, <subject>):**` and his. Never `<<<<<<<`, `=======`, `>>>>>>>`. A claim
   is dropped only on the person's explicit yes, or when a recorded decision settles it (name
   it). Ask. Write only what was approved. A teammate's frontmatter is edited only with the
   person's approval, though `AGENTS.md` otherwise forbids it. Say once: the hook's
   "a merge is in progress" line after each turn is expected while this runs.
5. **Indexes.** `_index.md` is generated: never by hand. Resolve `<main>/context.md` first.
   If `<main>` is gone, merge check, then `git -C 02-projects rm <main>/_index.md`. Otherwise
   merge check, take either side (`git -C 02-projects checkout --ours <main>/_index.md`),
   then run `python3 rollup.py <main>` from the brain root (exit 2: not a main; say so).
   Expect `AGENTS.local.md` in the brain to change: it is outside the clone, and the brain's
   own commit versions it.
6. **Check, then conclude.** Merge check. Then, on each resolved file:
   `grep -nE '^(<<<<<<<|=======$|>>>>>>>)' <file>` must print nothing. Record
   `OURS=$(git -C 02-projects rev-parse HEAD)` and the subs touched by your unpushed commits:
   `git -C 02-projects log --name-only --format= MERGE_HEAD..HEAD`. Merge check again, then
   `git -C 02-projects add <the resolved paths>` (never `-A`) and
   `git -C 02-projects commit --no-edit`. Run `python3 rollup.py` for each main touched; if
   an index changed, `git -C 02-projects add <main>/_index.md` and commit it
   (`projects: indexes regenerated`).
7. **Push.** From the brain root, run `sh ./auto-commit.sh`: it pushes when ahead and no
   `MERGE_HEAD` exists. Never `git -C 02-projects push`: the guard refuses it. Report its
   message. Do not force. If it reports a conflict again, someone pushed meanwhile: start over
   at step 2.
8. **What came in cleanly.** Two edits in different sections of one note merge without a
   conflict and can still contradict. For each sub of step 6, list
   `git -C 02-projects diff --name-only $OURS HEAD -- <main>/subprojects/<sub>/` for the
   person to read. After a clean pull at step 2 there is no `OURS` and no sub from step 6: list
   `git -C 02-projects diff --name-only $BEFORE HEAD` in full. When it prints nothing, say
   nothing came in.
9. Last, apply the rules filed under `### /sync-resolve` in `AGENTS.local.md` § Local rules,
   if there are any.

## Commands the person may run
Each carries its label on the line above, as `AGENTS.md` requires. The way back; your own
commit stays:

**Write**:
```
git -C 02-projects merge --abort
```

**Read only**:
```
git -C 02-projects status
```
