#!/usr/bin/env bash
# Tests for rollup.py, offline. Every case builds its own brain under mktemp -d.
# Output: one "PASS <case>" or "FAIL <case> — <why>" per case, then "<n> passed, <m> failed".

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

passed=0
failed=0
pass() { echo "PASS $1"; passed=$((passed + 1)); }
fail() { echo "FAIL $1 — $2"; failed=$((failed + 1)); }

has() { /usr/bin/grep -q -F -e "$2" "$1"; }
lacks() { ! /usr/bin/grep -q -F -e "$2" "$1"; }

# rollup <brain> [args...]: runs the script on a brain, stdout and stderr into $TMP/out, returns its code.
rollup() {
  local b=$1; shift
  ROLLUP_TODAY=${TODAY:-2026-12-01} python3 -I "$ROOT/rollup.py" --brain "$b" "$@" >"$TMP/out" 2>&1
}

new_brain() { local b="$TMP/$1"; mkdir -p "$b/02-projects"; echo "$b"; }

# mkmain <brain> <name> <status> [repo-line]
mkmain() {
  mkdir -p "$1/02-projects/$2/subprojects"
  printf -- '---\nproject: %s\nkind: main\nstatus: %s\n%s\nsummary: >-\n  the %s system\ntags: [project, main]\n---\n\n# body\n' \
    "$2" "$3" "${4:-repo: ''}" "$2" >"$1/02-projects/$2/context.md"
}

# mksub <brain> <main> <name> <status> <summary> [extra frontmatter text]
mksub() {
  local d="$1/02-projects/$2/subprojects/$3"
  mkdir -p "$d"
  printf -- '---\nproject: %s\nkind: sub\nparent: %s\nstatus: %s\nsummary: >-\n  %s\n%s\ntags: [project, sub]\n---\n\nBODY-NEVER-READ\n' \
    "$3" "$2" "$4" "$5" "${6:-related: []}" >"$d/context.md"
  [ "$4" = done ] && echo "# done" >"$d/summary.md"
  return 0
}

tree_brain() { printf '# L\n\n## Active projects\nintro\n\n%s\n## Local rules\nnone\n' "$1" >"$2/AGENTS.local.md"; }

webapp() { # a main with every status
  local b; b=$(new_brain "$1")
  mkmain "$b" web-app active
  mksub "$b" web-app login-timeout active "Fix the login timeout"
  mksub "$b" web-app search-filters active "Add search filters"
  mksub "$b" web-app sso-migration blocked "Move to SSO" $'blocker: >-\n  waiting for the identity team'
  mksub "$b" web-app dark-mode impl-done "Dark theme"
  mksub "$b" web-app cache-ttl done "Tune cache TTL"
  mksub "$b" web-app old-banner done "Remove the banner"
  mksub "$b" web-app later-thing paused "Maybe later"
  echo "$b"
}

case_example_reproduces() {
  local b="$TMP/ex"; mkdir -p "$b"; cp -r "$ROOT/.seed/02-projects" "$ROOT/.seed/AGENTS.local.md" "$b/"
  rollup "$b" --check example; local rc=$?
  [ $rc -eq 0 ] && [ ! -s "$TMP/out" ] && pass example-reproduces || fail example-reproduces "rc=$rc $(cat "$TMP/out")"
}

case_tree_multi_status() {
  local b; b=$(webapp t1); tree_brain '- **web-app** 🟢 — 🟢2 — the customer-facing app
  - old
' "$b"
  rollup "$b"
  local want='- **web-app** 🟢 — 🟢2 🔴1 🟡1 ⚪2 ⏸1 — the customer-facing app
  - login-timeout · search-filters
  - 🔴 sso-migration
  - 🟡 dark-mode
  - ⚪ cache-ttl · old-banner
  - ⏸ later-thing'
  [ "$(sed -n '/^- \*\*web-app/,/⏸/p' "$b/AGENTS.local.md")" = "$want" ] && pass tree-multi-status \
    || fail tree-multi-status "$(cat "$b/AGENTS.local.md")"
}

case_sections_and_links() {
  local b; b=$(webapp s1); local f="$b/02-projects/web-app/_index.md"
  rollup "$b"
  has "$f" '## Active (4)' && has "$f" '## Paused (1)' && has "$f" '## Done (2)' \
    && has "$f" '| [[02-projects/web-app/subprojects/cache-ttl/summary\|cache-ttl]] | ⚪ | Tune cache TTL | — |' \
    && has "$f" '| [[02-projects/web-app/subprojects/sso-migration/context\|sso-migration]] | 🔴 | Move to SSO | waiting for the identity team |' \
    && lacks "$f" 'Cross-project links' && lacks "$f" BODY-NEVER-READ && pass sections-done-links \
    || fail sections-done-links "$(cat "$f")"
  # row order inside Active: status then name
  [ "$(sed -n '/^## Active/,/^## Paused/p' "$f" | /usr/bin/grep -o -E '/(login-timeout|search-filters|sso-migration|dark-mode)/' | tr -d '/\n')" = login-timeoutsearch-filterssso-migrationdark-mode ] \
    && pass sort-order || fail sort-order "rows out of order"
}

case_empty_sections_omitted() {
  local b; b=$(new_brain e1); mkmain "$b" m active
  mksub "$b" m a active "A"
  rollup "$b"; local f="$b/02-projects/m/_index.md"
  has "$f" '## Active (1)' && lacks "$f" '## Paused' && lacks "$f" '## Done' && pass empty-sections-omitted || fail empty-sections-omitted "$(cat "$f")"
}

case_cross_links_and_related() {
  local b; b=$(new_brain r1); mkmain "$b" m active; mkmain "$b" other active
  mksub "$b" other o-sub active "x"
  mksub "$b" m a active "A" 'related: [other, o-sub, ghost]'
  rollup "$b"; local f="$b/02-projects/m/_index.md"
  has "$f" '## Cross-project links' \
    && has "$f" '- `a` → [[02-projects/other\|other]], `o-sub`, `ghost`' \
    && has "$TMP/out" 'WARN m/a: related names a project that does not exist: ghost' \
    && lacks "$TMP/out" 'WARN m/a: related names a project that does not exist: other' \
    && lacks "$TMP/out" 'does not exist: o-sub' && pass related-kinds || fail related-kinds "$(cat "$f" "$TMP/out")"
}

case_validations() {
  local b; b=$(new_brain v1); mkmain "$b" m active
  mksub "$b" m moved active "A" ; sed -i 's/^parent: m$/parent: elsewhere/' "$b/02-projects/m/subprojects/moved/context.md"
  mksub "$b" m noparent active "A"; sed -i '/^parent:/d' "$b/02-projects/m/subprojects/noparent/context.md"
  mksub "$b" m notsub active "A"; sed -i 's/^kind: sub/kind: main/' "$b/02-projects/m/subprojects/notsub/context.md"
  mksub "$b" m blk blocked "A"
  mksub "$b" m dn done "A"; rm "$b/02-projects/m/subprojects/dn/summary.md"
  mksub "$b" m long active "$(printf 'x%.0s' $(seq 1 161))"
  mksub "$b" m longb blocked "A" "blocker: $(printf 'y%.0s' $(seq 1 121))"
  mksub "$b" m weird bogus "A"
  rollup "$b"; local rc=$? o="$TMP/out" ok=1 w
  for w in 'WARN m/moved: parent is elsewhere' 'WARN m/noparent: parent is missing' 'WARN m/notsub: kind is not sub' \
    'WARN m/blk: status blocked with no blocker' 'WARN m/dn: status done with no summary.md' \
    'WARN m/long: summary is 161 chars' 'WARN m/longb: blocker is 121 chars' 'WARN m/weird: status'; do
    has "$o" "$w" || { ok=0; echo "missing: $w" >>"$TMP/why"; }
  done
  [ $rc -eq 0 ] && [ $ok -eq 1 ] && pass validations-warn-exit0 || fail validations-warn-exit0 "rc=$rc $(cat "$TMP/why" "$o" 2>/dev/null)"
  # reported, never fixed
  has "$b/02-projects/m/subprojects/moved/context.md" 'parent: elsewhere' && pass validations-not-fixed || fail validations-not-fixed "file changed"
}

case_frontmatter_forms() {
  local b; b=$(new_brain f1); mkmain "$b" m active 'repo: -'
  mksub "$b" m a active "line one
  line two | with pipe" 'blocker: -'
  rollup "$b"; local f="$b/02-projects/m/_index.md"
  has "$f" '· Repo `-`' && has "$f" 'line one line two \| with pipe | - |' && pass frontmatter-fold-and-dash \
    || fail frontmatter-fold-and-dash "$(cat "$f")"
}

case_empty_repo_renders_dash() {
  local b; b=$(new_brain f2); mkmain "$b" m active "repo: /srv/code"
  rollup "$b"
  has "$b/02-projects/m/_index.md" 'Repo `/srv/code`' && pass repo-verbatim || fail repo-verbatim "$(cat "$b/02-projects/m/_index.md")"
}

case_no_subs() {
  local b; b=$(new_brain n1); mkmain "$b" m active
  tree_brain '- **m** 🟢 — old description — more
' "$b"
  rollup "$b"; local f="$b/02-projects/m/_index.md"
  has "$f" '<!-- 2026-12-01 · 0 sub-projects -->' && lacks "$f" '## ' || { fail no-subs "$(cat "$f")"; return; }
  has "$b/AGENTS.local.md" '- **m** 🟢 — old description — more' && pass no-subs || fail no-subs "$(cat "$b/AGENTS.local.md")"
}

case_description_with_dash() {
  local b; b=$(new_brain d1); mkmain "$b" m active; mksub "$b" m a active A
  tree_brain '- **m** 🟢 — 🟢9 — keep — this — whole
' "$b"
  rollup "$b"
  has "$b/AGENTS.local.md" '- **m** 🟢 — 🟢1 — keep — this — whole' && pass description-kept || fail description-kept "$(cat "$b/AGENTS.local.md")"
}

case_tree_append() {
  local b; b=$(new_brain a1); mkmain "$b" m active; mksub "$b" m a active A
  tree_brain '- **zed** 🟢 — 🟢1 — z
  - zsub
' "$b"
  rollup "$b"
  has "$TMP/out" 'tree line appended' && [ "$(sed -n '/^- \*\*zed/,/^$/p' "$b/AGENTS.local.md" | sed -n 3,4p)" = '- **m** 🟢 — 🟢1 — the m system
  - a' ] && has "$b/AGENTS.local.md" '## Local rules' \
    && pass tree-append || fail tree-append "$(cat "$b/AGENTS.local.md" "$TMP/out")"
  # empty section: insert before the blank line that precedes the next heading
  printf '## Active projects\nintro\n\n## Local rules\n' >"$b/AGENTS.local.md"
  rollup "$b"
  [ "$(cat "$b/AGENTS.local.md")" = '## Active projects
intro
- **m** 🟢 — 🟢1 — the m system
  - a

## Local rules' ] && pass tree-append-empty-section || fail tree-append-empty-section "$(cat "$b/AGENTS.local.md")"
}

case_tree_only_own_lines() {
  local b; b=$(new_brain o1); mkmain "$b" m active; mksub "$b" m a active A
  tree_brain '- **x** 🟢 — 🟢1 — keep
  - xs
- **m** 🟢 — old
  - gone
tail line
' "$b"
  cp "$b/AGENTS.local.md" "$TMP/before"
  rollup "$b"
  diff <(sed 's/^- \*\*m\*\*.*//;/^  - gone$/d;/^  - a$/d' "$TMP/before") <(sed 's/^- \*\*m\*\*.*//;/^  - a$/d' "$b/AGENTS.local.md") >/dev/null \
    && has "$b/AGENTS.local.md" '  - xs' && has "$b/AGENTS.local.md" 'tail line' && lacks "$b/AGENTS.local.md" 'gone' \
    && pass tree-touches-only-own-lines || fail tree-touches-only-own-lines "$(cat "$b/AGENTS.local.md")"
}

case_no_local_file() {
  local b; b=$(new_brain l1); mkmain "$b" m active; mksub "$b" m a active A
  rollup "$b"; local rc=$?
  [ $rc -eq 0 ] && [ -f "$b/02-projects/m/_index.md" ] && [ ! -e "$b/AGENTS.local.md" ] \
    && has "$TMP/out" 'skipped (no AGENTS.local.md)' && pass no-local-file || fail no-local-file "rc=$rc $(cat "$TMP/out")"
}

case_missing_projects_dir() {
  local b="$TMP/mp"; mkdir -p "$b"
  rollup "$b"; local rc=$?
  [ $rc -eq 0 ] && has "$TMP/out" "no mains under $b/02-projects" && pass missing-02-projects || fail missing-02-projects "rc=$rc $(cat "$TMP/out")"
}

case_skipped_folders() {
  local b; b=$(new_brain k1); mkmain "$b" m active
  mkdir -p "$b/02-projects/_archive" "$b/02-projects/.hidden" "$b/02-projects/plain"; : >"$b/02-projects/file.txt"
  mkdir -p "$b/02-projects/sub-as-main"; printf -- '---\nkind: sub\n---\n' >"$b/02-projects/sub-as-main/context.md"
  rollup "$b"; local rc=$?
  [ $rc -eq 0 ] && has "$TMP/out" 'WARN plain: not a main, skipped' && has "$TMP/out" 'WARN sub-as-main: not a main, skipped' \
    && lacks "$TMP/out" '_archive' && lacks "$TMP/out" '.hidden' && lacks "$TMP/out" 'file.txt' && has "$TMP/out" 'm: 0 sub-projects' \
    && pass folders-skipped-nonmain-warned || fail folders-skipped-nonmain-warned "rc=$rc $(cat "$TMP/out")"
}

case_today_env() {
  local b; b=$(new_brain y1); mkmain "$b" m active
  TODAY=2026-03-04 rollup "$b"
  has "$b/02-projects/m/_index.md" '<!-- 2026-03-04 · 0 sub-projects -->' || { fail rollup-today "date not used"; return; }
  TODAY=2026-3-4 rollup "$b"; local rc=$?
  [ $rc -eq 2 ] && pass rollup-today || fail rollup-today "malformed value gave rc=$rc"
  TODAY=2026-13-45 rollup "$b"; rc=$?
  [ $rc -eq 2 ] && pass rollup-today-impossible-date || fail rollup-today-impossible-date "rc=$rc"
}

case_idempotent_and_date_only() {
  local b; b=$(webapp i1); tree_brain '' "$b"
  TODAY=2026-12-01 rollup "$b"; cp -r "$b" "$TMP/i1.copy"
  TODAY=2026-12-01 rollup "$b"
  diff -r "$b" "$TMP/i1.copy" >/dev/null && pass second-run-no-change || fail second-run-no-change "$(diff -r "$b" "$TMP/i1.copy" | head -5)"
  TODAY=2026-12-09 rollup "$b"
  diff -r "$b" "$TMP/i1.copy" >/dev/null && has "$b/02-projects/web-app/_index.md" '<!-- 2026-12-01 ·' \
    && pass later-date-no-change || fail later-date-no-change "$(diff -r "$b" "$TMP/i1.copy" | head -5)"
  mksub "$b" web-app new-one active "New"
  TODAY=2026-12-09 rollup "$b"
  has "$b/02-projects/web-app/_index.md" '<!-- 2026-12-09 · 8 sub-projects -->' && pass real-change-new-date || fail real-change-new-date "$(head -5 "$b/02-projects/web-app/_index.md")"
}

case_check_mode() {
  local b; b=$(webapp c1); tree_brain '' "$b"; cp -r "$b" "$TMP/c1.copy"
  rollup "$b" --check; local rc=$?
  diff -r "$b" "$TMP/c1.copy" >/dev/null && [ $rc -eq 1 ] && has "$TMP/out" 'would change' && has "$TMP/out" '_index.md' \
    && has "$TMP/out" 'AGENTS.local.md' && lacks "$TMP/out" 'sub-projects indexed' && pass check-writes-nothing-exit1 \
    || fail check-writes-nothing-exit1 "rc=$rc $(cat "$TMP/out")"
  rollup "$b"; rollup "$b" --check; rc=$?
  [ $rc -eq 0 ] && [ ! -s "$TMP/out" ] && pass check-clean-exit0 || fail check-clean-exit0 "rc=$rc $(cat "$TMP/out")"
}

case_named_main_errors() {
  local b; b=$(new_brain u1); mkmain "$b" m active; mkdir -p "$b/02-projects/plain"
  rollup "$b" ghost; local r1=$?
  rollup "$b" plain; local r2=$?
  rollup "$b" --bogus; local r3=$?
  [ $r1 -eq 2 ] && [ $r2 -eq 2 ] && [ $r3 -eq 2 ] && pass usage-errors-exit2 || fail usage-errors-exit2 "$r1 $r2 $r3"
  rollup "$b" m; [ $? -eq 0 ] && [ -f "$b/02-projects/m/_index.md" ] && pass named-main || fail named-main "$(cat "$TMP/out")"
}

case_skill_template_matches() {
  local b; b=$(webapp k2); mksub "$b" web-app linked active "L" 'related: [login-timeout]'; rollup "$b"
  local f="$b/02-projects/web-app/_index.md" skill="$ROOT/.agents/skills/rollup/SKILL.md" bad=0 l
  while IFS= read -r l; do
    l=${l//<main>/web-app}
    case "$l" in *'<'*|*YYYY*|*'(N)'*|'') continue ;; esac
    /usr/bin/grep -q -x -F -e "$l" "$f" || { bad=1; echo "not emitted: $l" >>"$TMP/why2"; }
  done < <(sed -n '/^### Output template/,/^```$/p' "$skill" | sed '1,/^```markdown/d;/^```$/d')
  [ $bad -eq 0 ] && pass skill-template-matches-script || fail skill-template-matches-script "$(cat "$TMP/why2")"
}

for c in $(declare -F | sed -n 's/^declare -f \(case_.*\)$/\1/p'); do "$c"; done
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
