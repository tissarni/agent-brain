#!/usr/bin/env bash
# The "Shared projects" step of ./setup.sh --update: 02-projects becomes a clone of the
# repository named by PROJECTS_REMOTE in brain.env. Same sandbox as tests/template-lifecycle.sh
# (tests/sandbox.sh), offline: every remote is a bare repository under mktemp -d.
# Output: one "PASS <case>" or "FAIL <case> — <why>" per case, then "<n> passed, <m> failed".

CASES=(key-missing folder-absent folder-empty ignored-only kept-twice other-origin
  hand-clone-tracked identical differs extra-tracked tracked-change untracked-files
  unreachable tracked-example seeds-shared second-machine)

. "$(dirname "$0")/sandbox.sh"

SUBJECT='stop tracking the projects folder: it is now a shared clone'

run_setup "$BRAIN" "${SETUP_ARGS[@]}" --kit "$KIT" >"$TMP/setup1.log" 2>&1 \
  || fail_all "first setup failed: $(tail -n 3 "$TMP/setup1.log" | paste -s -d'|')"
git -C "$BRAIN" add -A && git -C "$BRAIN" "${GIT_ID[@]}" commit -q -m "brain: first setup" \
  || fail_all "cannot commit the set-up brain"
EX=$TMP/base-example   # the brain as set up: the seeded example is tracked
cp -a "$BRAIN" "$EX"
run_setup "$BRAIN" --remove-example --yes >"$TMP/remove.log" 2>&1 || fail_all "remove-example failed"
git -C "$BRAIN" add -A && git -C "$BRAIN" "${GIT_ID[@]}" commit -q -m "brain: no example" \
  || fail_all "cannot commit after remove-example"
BASE=$BRAIN

B=""
nb() { # nb <name> [source]: a fresh copy of a set-up brain, in $B
  B=$TMP/b-$1
  cp -a "${2:-$BASE}" "$B"
}
bg() { git -C "$B" "$@"; }
bcommit() { bg add -A && bg "${GIT_ID[@]}" commit -q -m "$1"; }
setkey() { # setkey <url>: set the key in $B/brain.env and commit it
  if grep -q '^PROJECTS_REMOTE=' "$B/brain.env"; then
    sed -i "s|^PROJECTS_REMOTE=.*|PROJECTS_REMOTE=$1|" "$B/brain.env"
  else
    printf 'PROJECTS_REMOTE=%s\n' "$1" >>"$B/brain.env"
  fi
  bcommit "brain: key"
}
mkremote() { # mkremote <name> <rel=content>...: a bare repository holding those files
  local n=$1 w=$TMP/w-$1 f
  shift
  mkdir -p "$w" && git -C "$w" init -q -b main
  for f in "$@"; do
    mkdir -p "$w/$(dirname "${f%%=*}")"
    printf '%s\n' "${f#*=}" >"$w/${f%%=*}"
  done
  git -C "$w" add -A && git -C "$w" "${GIT_ID[@]}" commit -q -m notes
  git clone -q --bare "$w" "$TMP/r-$n.git"
  R=$TMP/r-$n.git
}
put() { mkdir -p "$B/02-projects/$(dirname "$1")" && printf '%s\n' "$2" >"$B/02-projects/$1"; }
upd() { run_setup "$B" --update --yes --kit "$KIT" >"$B.log" 2>&1; }
snap() { bg status --porcelain | paste -s -d'|'; }
ncommits() { bg rev-list --count HEAD; }
tmps() { find "$B" -maxdepth 1 -name '02-projects.tmp.*' | wc -l; }
tail_log() { tail -n 4 "$B.log" | paste -s -d'|'; }
excl_count() { grep -c -x -F '/02-projects/' "$B/.git/info/exclude" 2>/dev/null || true; }

NOTES=('a.md=alpha' 'b/c.md=gamma')

case_key_missing() {
  nb key-missing
  put keep.md "mine"; bcommit "brain: note"
  local before; before=$(ncommits)
  upd || { fail key-missing "exit $?: $(tail_log)"; return; }
  grep -q 'Shared projects' "$B.log" && { fail key-missing "the step printed"; return; }
  [ -f "$B/02-projects/keep.md" ] && [ ! -e "$B/02-projects/.git" ] || { fail key-missing "folder touched"; return; }
  [ "$(ncommits)" -eq "$before" ] && [ "$(excl_count)" = 0 ] && pass key-missing || fail key-missing "commit or exclude line written"
}

case_folder_absent() {
  nb folder-absent; mkremote absent "${NOTES[@]}"; setkey "$R"
  upd || { fail folder-absent "exit $?: $(tail_log)"; return; }
  [ -e "$B/02-projects/.git" ] && [ -f "$B/02-projects/b/c.md" ] || { fail folder-absent "no clone"; return; }
  [ "$(excl_count)" = 1 ] && [ -z "$(snap)" ] && pass folder-absent || fail folder-absent "exclude=$(excl_count) status=$(snap)"
}

case_folder_empty() {
  nb folder-empty; mkremote empty "${NOTES[@]}"; setkey "$R"
  mkdir -p "$B/02-projects"
  upd || { fail folder-empty "exit $?: $(tail_log)"; return; }
  [ -e "$B/02-projects/.git" ] && [ -f "$B/02-projects/a.md" ] && pass folder-empty || fail folder-empty "no clone"
}

case_ignored_only() {
  nb ignored-only; mkremote ign "${NOTES[@]}"; setkey "$R"
  put plan.lock "lock"; put x/doc.html "<html>"; mkdir -p "$B/02-projects/emptydir"
  upd || { fail ignored-only "exit $?: $(tail_log)"; return; }
  [ -e "$B/02-projects/.git" ] && [ -f "$B/02-projects/a.md" ] || { fail ignored-only "no clone"; return; }
  [ -f "$B/02-projects/plan.lock" ] && [ -f "$B/02-projects/x/doc.html" ] && [ -d "$B/02-projects/emptydir" ] || { fail ignored-only "files lost"; return; }
  [ "$(tmps)" -eq 0 ] && [ -z "$(snap)" ] || { fail ignored-only "tmp=$(tmps) status=$(snap)"; return; }
  [ -z "$(git -C "$B/02-projects" status --porcelain)" ] && pass ignored-only || fail ignored-only "clone not clean: $(git -C "$B/02-projects" status --porcelain | paste -s -d'|')"
}

case_kept_twice() {
  nb kept-twice; mkremote twice "${NOTES[@]}"; setkey "$R"
  upd || { fail kept-twice "first exit $?: $(tail_log)"; return; }
  local before; before=$(ncommits)
  upd || { fail kept-twice "second exit $?: $(tail_log)"; return; }
  grep -q 'kept 02-projects' "$B.log" || { fail kept-twice "no 'kept'"; return; }
  [ "$(ncommits)" -eq "$before" ] && [ "$(excl_count)" = 1 ] && [ -z "$(snap)" ] && pass kept-twice || fail kept-twice "commit, duplicate exclude or dirty tree"
}

case_other_origin() {
  nb other-origin; mkremote o1 "${NOTES[@]}"; local want=$R; mkremote o2 "${NOTES[@]}"
  setkey "$want"
  mkdir -p "$B/02-projects" && git -C "$B/02-projects" init -q -b main && git -C "$B/02-projects" remote add origin "$R"
  local before; before=$(ncommits)
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail other-origin "exit $rc"; return; }
  grep -q -F "$R" "$B.log" && grep -q -F "$want" "$B.log" || { fail other-origin "urls not named"; return; }
  [ "$(ncommits)" -eq "$before" ] && [ "$(excl_count)" = 0 ] && pass other-origin || fail other-origin "something changed"
}

case_hand_clone_tracked() {
  nb hand-clone; mkremote hand "${NOTES[@]}"; setkey "$R"
  put a.md alpha; put b/c.md gamma; bcommit "brain: notes"
  git -C "$B/02-projects" init -q -b main && git -C "$B/02-projects" remote add origin "$R"
  local before; before=$(ncommits)
  upd || { fail hand-clone-tracked "exit $?: $(tail_log)"; return; }
  [ -z "$(bg ls-files -- 02-projects)" ] || { fail hand-clone-tracked "still tracked"; return; }
  [ "$(ncommits)" -eq $((before + 1))  ] && [ "$(bg log -1 --format=%s)" = "$SUBJECT" ] || { fail hand-clone-tracked "commits: $(ncommits) vs $before; $(bg log -1 --format=%s)"; return; }
  [ -f "$B/02-projects/a.md" ] && [ "$(excl_count)" = 1 ] && [ -z "$(snap)" ] && pass hand-clone-tracked || fail hand-clone-tracked "files, exclude or status: $(snap)"
}

case_identical() {
  nb identical; mkremote ident "${NOTES[@]}"
  put a.md alpha; put b/c.md gamma; bcommit "brain: notes"
  setkey "$R"
  put plan.lock "runtime"
  local before; before=$(ncommits)
  upd || { fail identical "exit $?: $(tail_log)"; return; }
  [ -e "$B/02-projects/.git" ] || { fail identical "no .git"; return; }
  [ -z "$(bg ls-files -- 02-projects)" ] || { fail identical "still tracked"; return; }
  [ "$(excl_count)" = 1 ] || { fail identical "exclude lines: $(excl_count)"; return; }
  [ "$(ncommits)" -eq $((before + 1)) ] && [ "$(bg log -1 --format=%s)" = "$SUBJECT" ] || { fail identical "commit count or subject"; return; }
  [ -f "$B/02-projects/plan.lock" ] || { fail identical "run-time file lost"; return; }
  [ -z "$(snap)" ] || { fail identical "brain status: $(snap)"; return; }
  [ -z "$(git -C "$B/02-projects" status --porcelain)" ] || { fail identical "clone status: $(git -C "$B/02-projects" status --porcelain | paste -s -d'|')"; return; }
  [ "$(tmps)" -eq 0 ] || { fail identical "temporary clone left"; return; }
  local ex; ex=$(git -C "$B/02-projects" rev-parse --git-path info/exclude)
  [ "$(grep -c -x -F '**/*.lock' "$B/02-projects/$ex")" = 1 ] || { fail identical "clone exclude lacks the run-time patterns"; return; }
  before=$(ncommits)
  upd || { fail identical "second exit $?"; return; }
  [ "$(ncommits)" -eq "$before" ] && [ "$(excl_count)" = 1 ] && pass identical || fail identical "second run changed something"
}

case_differs() {
  nb differs; mkremote diff 'a.md=ALPHA' 'b/c.md=gamma'
  put a.md alpha; put b/c.md gamma; bcommit "brain: notes"
  setkey "$R"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail differs "exit $rc"; return; }
  grep -q 'a.md' "$B.log" || { fail differs "path not listed"; return; }
  [ -n "$(bg ls-files -- 02-projects)" ] && [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] && [ -z "$(snap)" ] \
    && pass differs || fail differs "state changed"
}

case_extra_tracked() {
  nb extra; mkremote extra 'a.md=alpha' 'b/c.md=gamma' 'd.md=delta'
  put a.md alpha; put b/c.md gamma; bcommit "brain: notes"
  setkey "$R"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail extra-tracked "exit $rc"; return; }
  grep -q 'd.md' "$B.log" && [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] && pass extra-tracked || fail extra-tracked "not listed or changed"
}

case_tracked_change() {
  nb tracked-change; mkremote chg "${NOTES[@]}"
  put a.md alpha; put b/c.md gamma; bcommit "brain: notes"
  setkey "$R"
  put a.md "edited"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail tracked-change "exit $rc"; return; }
  [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] && [ "$(cat "$B/02-projects/a.md")" = edited ] && pass tracked-change || fail tracked-change "state changed"
}

case_untracked_files() {
  nb untracked; mkremote unt "${NOTES[@]}"; setkey "$R"
  put draft.md "not committed"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail untracked-files "exit $rc"; return; }
  grep -q 'draft.md' "$B.log" && [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] && [ -f "$B/02-projects/draft.md" ] && pass untracked-files || fail untracked-files "not listed or changed"
}

case_unreachable() {
  nb unreachable
  put a.md alpha; bcommit "brain: notes"
  setkey "$TMP/nope.git"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail unreachable "exit $rc"; return; }
  [ -n "$(bg ls-files -- 02-projects)" ] && [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] && [ -z "$(snap)" ] && pass unreachable || fail unreachable "state changed"
}

case_tracked_example() {
  nb tracked-example "$EX"; mkremote exrem "${NOTES[@]}"; setkey "$R"
  upd; local rc=$?
  [ "$rc" -eq 1 ] || { fail tracked-example "exit $rc"; return; }
  grep -q -e '--remove-example' "$B.log" || { fail tracked-example "message does not name --remove-example"; return; }
  [ ! -e "$B/02-projects/.git" ] && [ "$(tmps)" -eq 0 ] || { fail tracked-example "state changed"; return; }
  # The way out: remove the example, unset the key, commit, set the key, commit, update.
  setkey ""
  run_setup "$B" --remove-example --yes >"$B.log" 2>&1 || { fail tracked-example "remove-example: $(tail_log)"; return; }
  bcommit "brain: no example"
  setkey "$R"
  upd || { fail tracked-example "update after the way out: exit $?: $(tail_log)"; return; }
  [ -e "$B/02-projects/.git" ] && [ -f "$B/02-projects/a.md" ] && pass tracked-example || fail tracked-example "no clone after the way out"
}

case_seeds_shared() {
  local s=$TMP/seeded
  git clone -q "$TMP/template.git" "$s"
  git -C "$s" remote rename origin template
  mkremote seedrem "${NOTES[@]}"
  printf 'DEFAULT_BACKEND=claude\nPROJECTS_REMOTE=%s\n' "$R" >"$s/brain.env"
  run_setup "$s" "${SETUP_ARGS[@]}" --kit "$KIT" >"$TMP/seeded.log" 2>&1
  [ ! -e "$s/02-projects/example" ] || { fail seeds-shared "setup mode wrote the example"; return; }
  grep -q '^EXAMPLE=removed' "$s/brain.env" && { fail seeds-shared "setup mode recorded EXAMPLE=removed"; return; }
  # update mode: an example deleted by hand is not recorded as removed either
  nb seeds-update "$EX"
  bg rm -r -q 02-projects/example && bcommit "brain: no example"
  sed -i "/^EXAMPLE=/d" "$B/brain.env"; bcommit "brain: no EXAMPLE key" >/dev/null 2>&1 || true
  setkey "$R"
  upd || { fail seeds-shared "update exit $?: $(tail_log)"; return; }
  [ ! -e "$B/02-projects/example" ] || { fail seeds-shared "update mode wrote the example"; return; }
  grep -q '^EXAMPLE=removed' "$B/brain.env" && { fail seeds-shared "update mode recorded EXAMPLE=removed"; return; }
  pass seeds-shared
}

case_second_machine() {
  nb machine1; mkremote m2 "${NOTES[@]}"; setkey "$R"
  local m=$TMP/machine2
  git clone -q "$B" "$m"
  B=$m
  upd; local rc=$?
  [ "$rc" -eq 1 ] && grep -q "no 'template' remote" "$B.log" || { fail second-machine "expected the template-remote refusal, exit $rc"; return; }
  git -C "$m" remote add template "$TMP/template.git"
  git -C "$m" remote set-url --push template DISABLED
  upd || { fail second-machine "update exit $?: $(tail_log)"; return; }
  [ -e "$m/02-projects/.git" ] && [ -f "$m/02-projects/b/c.md" ] && [ -z "$(snap)" ] && pass second-machine || fail second-machine "no clone or dirty: $(snap)"
}

case_key_missing
case_folder_absent
case_folder_empty
case_ignored_only
case_kept_twice
case_other_origin
case_hand_clone_tracked
case_identical
case_differs
case_extra_tracked
case_tracked_change
case_untracked_files
case_unreachable
case_tracked_example
case_seeds_shared
case_second_machine

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
