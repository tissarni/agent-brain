#!/usr/bin/env bash
# Tests for the shared-projects half of auto-commit.sh (PROJECTS_REMOTE set, the projects
# folder a clone of a shared repository). Offline: every remote is a local bare repository.
# Every case builds its own fixture under mktemp -d; nothing touches this worktree.
# Output: one "PASS <case>" or "FAIL <case> — <why>" per case, then "<n> passed, <m> failed".

# The launcher's git config override would send commits to its hooks instead of the ones under test.
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_SSH GIT_SSH_COMMAND

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

passed=0
failed=0
OUT=""
RC=0

pass() { echo "PASS $1"; passed=$((passed + 1)); }
fail() { echo "FAIL $1 — $2"; failed=$((failed + 1)); }

ident() { # ident <repo>
  git -C "$1" config user.name tester
  git -C "$1" config user.email tester@example.invalid
  git -C "$1" config commit.gpgsign false
}

# msg: the systemMessage of $OUT ("" when none); non-zero when $OUT is not one JSON object.
msg() {
  printf '%s' "$OUT" | python3 -c '
import json, sys
raw = sys.stdin.read()
if not raw.strip():
    print("")
    sys.exit(0)
d = json.loads(raw)
assert isinstance(d, dict)
print(d.get("systemMessage", ""))'
}

# mkmain <dir> <name>; mksub <dir> <main> <name> <status>
mkmain() {
  mkdir -p "$1/$2/subprojects"
  printf -- '---\nproject: %s\nkind: main\nstatus: active\nrepo: ""\nsummary: >-\n  the %s system\ntags: [project, main]\n---\n\n# body\n' "$2" "$2" > "$1/$2/context.md"
}
mksub() {
  mkdir -p "$1/$2/subprojects/$3"
  printf -- '---\nproject: %s\nkind: sub\nparent: %s\nstatus: %s\nsummary: >-\n  a feature\nrelated: []\ntags: [project, sub]\n---\n\nbody\n' "$3" "$2" "$4" > "$1/$2/subprojects/$3/context.md"
}

# fixture <name> [noclone] [norollup] [nokey]: sets R (bare remote), OB (the other writer's
# brain), O (its clone), B (our brain), C (our clone, at B/02-projects).
fixture() {
  local n=$1; shift
  local opt noclone= norollup= nokey=
  for opt in "$@"; do
    case $opt in noclone) noclone=1 ;; norollup) norollup=1 ;; nokey) nokey=1 ;; esac
  done
  local base="$TMP/$n"
  R="$base/remote.git"; OB="$base/obrain"; O="$OB/02-projects"; B="$base/brain"; C="$B/02-projects"
  mkdir -p "$base" "$OB"
  git init -q --bare "$R"
  git -C "$R" symbolic-ref HEAD refs/heads/main
  # The other writer seeds the shared repository.
  git clone -q "$R" "$O" 2>/dev/null
  ident "$O"
  git -C "$O" checkout -q -b main
  mkmain "$O" alpha
  mksub "$O" alpha one active
  mkmain "$O" beta
  echo base > "$O/alpha/notes.md"
  echo beta > "$O/beta/notes.md"
  printf '# L\n\n## Active projects\nintro\n\n- **alpha** 🟢 — 🟢1 — x\n\n## Local rules\nnone\n' > "$OB/AGENTS.local.md"
  ROLLUP_TODAY=2026-12-01 python3 -I "$ROOT/rollup.py" --brain "$OB" >/dev/null 2>&1
  git -C "$O" add -A && git -C "$O" commit -q -m seed
  git -C "$O" push -q -u origin main 2>/dev/null
  # Our brain.
  mkdir -p "$B"
  git -C "$B" init -q
  ident "$B"
  cp "$ROOT/auto-commit.sh" "$B/"
  [ -n "$norollup" ] || cp "$ROOT/rollup.py" "$B/"
  cp "$OB/AGENTS.local.md" "$B/"
  if [ -n "$nokey" ]; then echo 'CODE_ROOT=~/x' > "$B/brain.env"; else printf 'CODE_ROOT=~/x\nPROJECTS_REMOTE=%s\n' "$R" > "$B/brain.env"; fi
  git -C "$B" add -A && git -C "$B" commit -q -m init
  if [ -n "$noclone" ]; then
    mkdir -p "$C"; echo note > "$C/loose.md"
  else
    git clone -q "$R" "$C" 2>/dev/null
    ident "$C"
  fi
}

# run_hook: runs the hook in $B; sets OUT (stdout), RC, and the HEADs before and after.
run_hook() {
  BB=$(git -C "$B" rev-parse HEAD)
  CB=$(git -C "$C" rev-parse HEAD 2>/dev/null)
  OUT=$(sh "$B/auto-commit.sh" 2>/dev/null); RC=$?
  BA=$(git -C "$B" rev-parse HEAD)
  CA=$(git -C "$C" rev-parse HEAD 2>/dev/null)
}

# other_push <file> <content> [commit msg]: the other writer commits a file and pushes.
other_push() {
  mkdir -p "$(dirname "$O/$1")"
  printf '%s\n' "$2" > "$O/$1"
  git -C "$O" add -A && git -C "$O" commit -q -m "${3:-other}" && git -C "$O" push -q origin main 2>/dev/null
}

remote_head() { git -C "$R" rev-parse refs/heads/main; }
subject() { git -C "$C" log -1 --format=%s "${1:-HEAD}"; }
no_markers() { ! grep -rq -e '^<<<<<<<' -e '^>>>>>>>' --exclude-dir=.git "$C"; }

case_off_unchanged() {
  fixture off nokey
  echo local > "$C/alpha/notes.md"
  local st; st="$(git -C "$C" status --porcelain)|$(git -C "$C" for-each-ref)|$(cat "$C/.git/index" | md5sum)"
  run_hook
  local st2; st2="$(git -C "$C" status --porcelain)|$(git -C "$C" for-each-ref)|$(cat "$C/.git/index" | md5sum)"
  [ "$RC" -eq 0 ] && [ "$OUT" = '{"suppressOutput": true}' ] || { fail off-unchanged "rc $RC out: $OUT"; return; }
  [ "$BB" != "$BA" ] || { fail off-unchanged "brain HEAD did not move"; return; }
  [ "$CB" = "$CA" ] && [ "$st" = "$st2" ] || { fail off-unchanged "clone changed"; return; }
  [ "$(remote_head)" = "$(git -C "$O" rev-parse HEAD)" ] || { fail off-unchanged "remote moved"; return; }
  pass off-unchanged
}

case_key_without_clone() {
  fixture noclone noclone
  run_hook
  local m; m=$(msg) || { fail key-without-clone "bad JSON: $OUT"; return; }
  [ "$RC" -eq 0 ] && [[ "$m" == "shared projects: PROJECTS_REMOTE is set but the projects folder is not a clone"*"./setup.sh --update" ]] \
    || { fail key-without-clone "rc $RC msg: $m"; return; }
  [ ! -e "$C/.git" ] || { fail key-without-clone "created a .git"; return; }
  [ "$(remote_head)" = "$(git -C "$O" rev-parse HEAD)" ] && pass key-without-clone || fail key-without-clone "remote moved"
}

case_local_change_pushed() {
  fixture local
  echo local > "$C/alpha/notes.md"
  run_hook
  [ "$RC" -eq 0 ] && [ -z "$OUT" ] || { fail local-change-pushed "rc $RC out: $OUT"; return; }
  [ "$(subject)" = "projects: alpha (1 file)" ] || { fail local-change-pushed "subject: $(subject)"; return; }
  [ "$(remote_head)" = "$(git -C "$C" rev-parse HEAD)" ] && pass local-change-pushed || fail local-change-pushed "not pushed"
}

case_subject_areas() {
  fixture areas
  echo x > "$C/README.md"; echo x > "$C/_misc.md"; echo x > "$C/alpha/a.md"; echo x > "$C/beta/b.md"
  run_hook
  [ "$(subject)" = "projects: alpha, beta, shared (4 files)" ] && pass subject-areas || fail subject-areas "subject: $(subject)"
}

case_nothing_to_do() {
  fixture nothing
  run_hook
  [ "$RC" -eq 0 ] && [ -z "$OUT" ] && [ "$CB" = "$CA" ] && [ "$BB" = "$BA" ] && pass nothing-to-do || fail nothing-to-do "rc $RC out: $OUT"
}

case_clean_pull() {
  fixture pull
  other_push beta/other.md theirs
  echo local > "$C/alpha/notes.md"
  run_hook
  [ "$RC" -eq 0 ] || { fail clean-pull "rc $RC"; return; }
  [ -f "$C/beta/other.md" ] && [ "$(cat "$C/alpha/notes.md")" = local ] || { fail clean-pull "files not merged"; return; }
  [ "$(remote_head)" = "$(git -C "$C" rev-parse HEAD)" ] || { fail clean-pull "not pushed"; return; }
  git -C "$C" log --format=%s | grep -q '^projects: alpha (1 file)$' && no_markers && [ -z "$(msg)" ] && pass clean-pull || fail clean-pull "log or message: $OUT"
}

case_conflict_on_note() {
  fixture conflict
  other_push alpha/notes.md "their line"
  echo "my line" > "$C/alpha/notes.md"
  run_hook
  local m; m=$(msg) || { fail conflict-on-note "bad JSON: $OUT"; return; }
  [ "$RC" -eq 0 ] && [[ "$m" == "shared projects: merge conflict in 1 file(s)"*"run /sync-resolve" ]] || { fail conflict-on-note "rc $RC msg: $m"; return; }
  git -C "$C" rev-parse -q --verify MERGE_HEAD >/dev/null && { fail conflict-on-note "MERGE_HEAD left"; return; }
  no_markers && [ "$(cat "$C/alpha/notes.md")" = "my line" ] || { fail conflict-on-note "file touched"; return; }
  [ "$(subject)" = "projects: alpha (1 file)" ] || { fail conflict-on-note "local commit lost: $(subject)"; return; }
  git -C "$C" merge-base --is-ancestor HEAD "$(remote_head)" 2>/dev/null && { fail conflict-on-note "commit reached the remote"; return; }
  pass conflict-on-note
}

case_conflict_repeats() {
  fixture repeat
  other_push alpha/notes.md "their line"
  echo "my line" > "$C/alpha/notes.md"
  run_hook; local m1; m1=$(msg); local h1=$CA
  run_hook; local m2; m2=$(msg)
  [ -n "$m1" ] && [ "$m1" = "$m2" ] && [ "$h1" = "$CA" ] && [ "$RC" -eq 0 ] && no_markers && pass conflict-repeats || fail conflict-repeats "m1: $m1 / m2: $m2"
}

case_merge_in_progress() {
  fixture inprog
  other_push alpha/notes.md "their line"
  echo "my line" > "$C/alpha/notes.md"
  git -C "$C" add -A && git -C "$C" commit -q -m mine
  git -C "$C" fetch -q origin
  git -C "$C" merge origin/main >/dev/null 2>&1   # stops on a conflict, as a person's merge would
  git -C "$C" rev-parse -q --verify MERGE_HEAD >/dev/null || { fail merge-in-progress "fixture: no merge"; return; }
  echo "half resolved" > "$C/alpha/notes.md"
  local st; st="$(git -C "$C" status --porcelain)"
  run_hook
  local m; m=$(msg) || { fail merge-in-progress "bad JSON: $OUT"; return; }
  [ "$RC" -eq 0 ] && [[ "$m" == "shared projects: a merge is in progress"*"/sync-resolve" ]] || { fail merge-in-progress "rc $RC msg: $m"; return; }
  git -C "$C" rev-parse -q --verify MERGE_HEAD >/dev/null && [ "$CB" = "$CA" ] && [ "$st" = "$(git -C "$C" status --porcelain)" ] \
    && [ "$(cat "$C/alpha/notes.md")" = "half resolved" ] && pass merge-in-progress || fail merge-in-progress "the merge was touched"
}

case_remote_unreachable() {
  fixture unreach
  git -C "$C" remote set-url origin "$TMP/does-not-exist.git"
  echo local > "$C/alpha/notes.md"
  run_hook
  local m; m=$(msg) || { fail remote-unreachable "bad JSON: $OUT"; return; }
  [ "$RC" -eq 0 ] && [ "$m" = "shared projects: pull failed — local commits kept, not pushed" ] && [ "$(subject)" = "projects: alpha (1 file)" ] \
    && pass remote-unreachable || fail remote-unreachable "rc $RC msg: $m"
}

case_rollup_after_pull() {
  fixture rollup
  mksub "$O" alpha one paused
  git -C "$O" add -A && git -C "$O" commit -q -m "pause one" && git -C "$O" push -q origin main 2>/dev/null
  run_hook
  [ "$RC" -eq 0 ] && [ -z "$(msg)" ] || { fail rollup-after-pull "rc $RC out: $OUT"; return; }
  [ "$(subject)" = "projects: indexes regenerated" ] || { fail rollup-after-pull "subject: $(subject)"; return; }
  [ "$(git -C "$C" diff --name-only HEAD~1 HEAD)" = "alpha/_index.md" ] || { fail rollup-after-pull "changed: $(git -C "$C" diff --name-only HEAD~1 HEAD)"; return; }
  [ "$(remote_head)" = "$(git -C "$C" rev-parse HEAD)" ] && pass rollup-after-pull || fail rollup-after-pull "not pushed"
}

case_no_rollup_script() {
  fixture norollup norollup
  other_push beta/other.md theirs
  echo local > "$C/alpha/notes.md"
  run_hook
  [ "$RC" -eq 0 ] && [ -z "$OUT" ] && [ -f "$C/beta/other.md" ] || { fail no-rollup-script "rc $RC out: $OUT"; return; }
  git -C "$C" log --format=%s | grep -q 'indexes regenerated' && { fail no-rollup-script "regenerated without the script"; return; }
  [ "$(remote_head)" = "$(git -C "$C" rev-parse HEAD)" ] && pass no-rollup-script || fail no-rollup-script "not pushed"
}

case_conflict_on_index_only() {
  fixture index
  other_push alpha/_index.md "their index"
  echo "my index" > "$C/alpha/_index.md"
  run_hook
  [ "$RC" -eq 0 ] && [ -z "$(msg)" ] || { fail conflict-on-index-only "rc $RC out: $OUT"; return; }
  git -C "$C" rev-parse -q --verify MERGE_HEAD >/dev/null && { fail conflict-on-index-only "MERGE_HEAD left"; return; }
  no_markers || { fail conflict-on-index-only "marker left"; return; }
  grep -q 'GENERATED by /rollup' "$C/alpha/_index.md" && ! grep -q -e 'my index' -e 'their index' "$C/alpha/_index.md" \
    || { fail conflict-on-index-only "index not regenerated"; return; }
  [ "$(remote_head)" = "$(git -C "$C" rev-parse HEAD)" ] && [ -z "$(git -C "$C" status --porcelain)" ] && pass conflict-on-index-only || fail conflict-on-index-only "not pushed or dirty"
}

case_conflict_index_and_note() {
  fixture mixed
  other_push alpha/_index.md "their index"
  printf 'x\n' > "$O/alpha/notes.md"; git -C "$O" add -A && git -C "$O" commit -q -m n && git -C "$O" push -q origin main 2>/dev/null
  echo "my index" > "$C/alpha/_index.md"; echo "my note" > "$C/alpha/notes.md"
  run_hook
  local m; m=$(msg)
  [[ "$m" == *"merge conflict in 2 file(s)"*"run /sync-resolve" ]] && ! git -C "$C" rev-parse -q --verify MERGE_HEAD >/dev/null && no_markers \
    && pass conflict-index-and-note || fail conflict-index-and-note "msg: $m"
}

case_one_json_object() {
  fixture json
  cp "$ROOT/template.manifest" "$ROOT/template-files.sh" "$ROOT/AGENTS.md" "$B/"
  git -C "$B" add -A -- . ':(exclude)02-projects' && git -C "$B" commit -q -m kit
  git -C "$B" remote add template https://example.invalid/t.git
  git -C "$C" remote set-url origin "$TMP/does-not-exist.git"
  echo local > "$C/alpha/notes.md"
  echo change >> "$B/AGENTS.md"
  run_hook
  [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" -eq 1 ] || { fail one-json-object "not one line: $OUT"; return; }
  local m; m=$(msg) || { fail one-json-object "bad JSON: $OUT"; return; }
  [[ "$m" == "shared projects: pull failed"*" · template-owned files changed"* ]] && [ "$BB" != "$BA" ] \
    && pass one-json-object || fail one-json-object "msg: $m"
}

case_brain_does_not_stage_clone() {
  fixture nostage
  echo local > "$C/alpha/notes.md"
  echo note > "$B/notes.md"
  run_hook
  [ "$BB" != "$BA" ] || { fail brain-does-not-stage-clone "brain HEAD did not move"; return; }
  [ -z "$(git -C "$B" ls-tree -r HEAD | grep -e 02-projects)" ] && git -C "$B" ls-tree -r HEAD --name-only | grep -qx notes.md \
    && pass brain-does-not-stage-clone || fail brain-does-not-stage-clone "02-projects in the brain commit"
}

case_resolve_skill_exists() {
  local n
  n=$(grep -o 'run /[a-z-]*"' "$ROOT/auto-commit.sh" | head -1 | sed 's|run /||; s|"||')
  [ "$n" = "sync-resolve" ] && [ -f "$ROOT/.agents/skills/$n/SKILL.md" ] \
    && pass resolve-skill-exists || fail resolve-skill-exists "hook names '$n'"
}

case_off_unchanged
case_key_without_clone
case_local_change_pushed
case_subject_areas
case_nothing_to_do
case_clean_pull
case_conflict_on_note
case_conflict_repeats
case_merge_in_progress
case_remote_unreachable
case_rollup_after_pull
case_no_rollup_script
case_conflict_on_index_only
case_conflict_index_and_note
case_one_json_object
case_brain_does_not_stage_clone
case_resolve_skill_exists

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
