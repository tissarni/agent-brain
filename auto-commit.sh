#!/usr/bin/env sh
# Commit whatever changed in the vault, with a message derived from the paths touched.
# Wired to the Claude Code Stop hook so the vault versions itself without anyone thinking
# about it. Safe to run by hand at any time.
#
# Hermes calls it as an on_session_end hook with --hermes-hook (see below).
#
# Always exits 0 — a failed auto-commit must never break the session or a turn.

cd "$(dirname "$0")" || exit 0

# As a hermes on_session_end hook (setup.sh registers it): commit only when the hermes
# process ran in this brain or below it. Its JSON payload on stdin names that directory.
if [ "${1-}" = --hermes-hook ]; then
  CWD=$(python3 -I -c 'import json, sys; print(json.load(sys.stdin).get("cwd") or "")' 2>/dev/null) || exit 0
  [ -n "$CWD" ] && [ -d "$CWD" ] || exit 0
  CWD=$(cd "$CWD" && pwd -P) || exit 0
  case "$CWD/" in "$(pwd -P)"/*) ;; *) exit 0 ;; esac
fi
git rev-parse --git-dir >/dev/null 2>&1 || exit 0

# Keep the generated skills mirror fresh FIRST. Otherwise the pre-commit guard
# would reject this commit and changes would pile up unversioned and unnoticed —
# exactly the failure this whole setup exists to prevent.
[ -f ./sync-skills.sh ] && sh ./sync-skills.sh --apply >/dev/null 2>&1

# --- Shared projects repository --------------------------------------------------------
# Shared mode: brain.env has a non-empty PROJECTS_REMOTE and the projects folder holds its
# own .git (a clone of the shared repository). Then that clone is committed, merged with
# its remote (never a rebase) and pushed, BEFORE the brain commit below, so a tree line
# rollup.py rewrites lands in this run's brain commit. Messages are collected, and the one
# JSON object is printed at the end. Without PROJECTS_REMOTE none of this runs.
P=02-projects
SHARED_MSG=""
SHARED_ON=""
PROJECTS_REMOTE=$(sed -n 's/^PROJECTS_REMOTE=//p' ./brain.env 2>/dev/null | head -1 | tr -d '\r')

in_merge() { git -C "$P" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; }

# rgit <git args>: git in the clone against the remote, bounded to fit the 30 s hook timeout
# and never waiting for a person. SSH is bounded only when nothing configures it already.
rgit() {
  if [ -z "${GIT_SSH_COMMAND-}" ] && [ -z "${GIT_SSH-}" ] \
     && [ -z "$(git -C "$P" config core.sshCommand 2>/dev/null)" ]; then
    GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=5' \
      git -C "$P" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=10 "$@"
  else
    GIT_TERMINAL_PROMPT=0 git -C "$P" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=10 "$@"
  fi
}

# Subject areas: first path segment when it is a folder not starting with _ or ., else shared.
shared_commit() {
  git -C "$P" add -A >/dev/null 2>&1
  git -C "$P" diff --cached --quiet 2>&1 && return 0
  SFILES=$(git -C "$P" -c core.quotepath=off diff --cached --name-only | wc -l | tr -d ' ')
  SALL=$(git -C "$P" -c core.quotepath=off diff --cached --name-only | awk -F/ '
    NF > 1 && $1 !~ /^[_.]/ { print $1; next }
    { print "shared" }' | sort -u)
  SN=$(printf '%s\n' "$SALL" | grep -c .)
  SAREAS=$(printf '%s\n' "$SALL" | head -4 | paste -sd, - | sed 's/,/, /g')
  [ "$SN" -gt 4 ] && SAREAS="$SAREAS +$((SN - 4)) more"
  if [ "$SFILES" -eq 1 ]; then SCOUNT="1 file"; else SCOUNT="$SFILES files"; fi
  git -C "$P" commit -q -m "projects: $SAREAS ($SCOUNT)" >/dev/null 2>&1 && return 0
  SHARED_MSG="shared projects: commit failed — run it by hand in $P to see why"
  return 1
}

# Regenerate the indexes, commit them when they changed.
shared_rollup() {
  [ -f ./rollup.py ] && command -v python3 >/dev/null 2>&1 || return 1
  python3 -I ./rollup.py >/dev/null 2>&1
}

# A merge stopped on conflicts: resolve it only when every conflicted path is an _index.md
# and rollup.py can regenerate them; otherwise abort. Every step checks MERGE_HEAD first.
shared_conflict() {
  CONFLICTS=$(git -C "$P" -c core.quotepath=off diff --name-only --diff-filter=U)
  NCONF=$(printf '%s\n' "$CONFLICTS" | grep -c .)
  OK=1
  [ -f ./rollup.py ] && command -v python3 >/dev/null 2>&1 || OK=""
  if [ -n "$OK" ]; then
    # Only _index.md files qualify.
    printf '%s\n' "$CONFLICTS" | grep -qv '^\(.*/\)\{0,1\}_index\.md$' && OK=""
  fi
  if [ -n "$OK" ]; then
    NL='
'
    OLDIFS=$IFS; IFS=$NL
    for f in $CONFLICTS; do
      in_merge || { OK=""; break; }
      if git -C "$P" ls-files -u -- "$f" | awk '$3 == 3 { found = 1 } END { exit !found }'; then
        git -C "$P" checkout --theirs -- "$f" >/dev/null 2>&1 || { OK=""; break; }
      else
        # Their side deleted it: accept that only when the main itself is gone.
        [ -f "$P/$(dirname "$f")/context.md" ] && { OK=""; break; }
        rm -f "$P/$f"
      fi
      in_merge || { OK=""; break; }
      git -C "$P" add -A -- "$f" >/dev/null 2>&1 || { OK=""; break; }
    done
    IFS=$OLDIFS
  fi
  if [ -n "$OK" ]; then
    in_merge && shared_rollup || OK=""
  fi
  if [ -n "$OK" ]; then
    in_merge && git -C "$P" add -A >/dev/null 2>&1 || OK=""
  fi
  if [ -n "$OK" ]; then
    [ -z "$(git -C "$P" diff --name-only --diff-filter=U)" ] || OK=""
  fi
  if [ -n "$OK" ]; then
    in_merge && git -C "$P" commit -q --no-edit >/dev/null 2>&1 || OK=""
  fi
  if [ -z "$OK" ]; then
    in_merge && git -C "$P" merge --abort >/dev/null 2>&1
    SHARED_MSG="shared projects: merge conflict in $NCONF file(s) — your commit is kept, not pushed; run /sync-resolve"
    return 1
  fi
  return 0
}

shared_sync() {
  if [ ! -e "$P/.git" ]; then
    SHARED_MSG="shared projects: PROJECTS_REMOTE is set but the projects folder is not a clone — run ./setup.sh --update"
    return 0
  fi
  SHARED_ON=1
  if in_merge; then
    SHARED_MSG="shared projects: a merge is in progress — finish it with /sync-resolve"
    return 0
  fi
  shared_commit || return 0
  PRE=$(git -C "$P" rev-parse HEAD 2>/dev/null)
  if ! rgit pull --no-rebase --ff --no-edit >/dev/null 2>&1; then
    if in_merge; then
      shared_conflict || return 0
    else
      SHARED_MSG="shared projects: pull failed — local commits kept, not pushed"
      return 0
    fi
  elif [ "$(git -C "$P" rev-parse HEAD 2>/dev/null)" != "$PRE" ]; then
    # The pull brought commits: regenerate the indexes, commit what changed.
    if shared_rollup; then
      git -C "$P" add -A >/dev/null 2>&1
      git -C "$P" diff --cached --quiet 2>&1 \
        || git -C "$P" commit -q -m "projects: indexes regenerated" >/dev/null 2>&1
    fi
  fi
  AHEAD=$(git -C "$P" rev-list --count '@{u}..HEAD' 2>/dev/null)
  case "$AHEAD" in ''|0|*[!0-9]*) return 0 ;; esac
  rgit push -q >/dev/null 2>&1 \
    || SHARED_MSG="shared projects: push failed — local commits kept"
  return 0
}

if [ -n "$PROJECTS_REMOTE" ]; then shared_sync; fi
# In shared mode the clone is never staged by the brain: git would record it as an
# embedded repository link.
if [ -n "$SHARED_ON" ]; then BRAIN_ADD=1; else BRAIN_ADD=""; fi

# Refresh the docs site (HTML pages + index, outside the repo). Backgrounded and
# silenced: it must never slow the hook down or fail the turn.
[ -f ./build-docs-site.py ] && command -v python3 >/dev/null 2>&1 \
  && python3 ./build-docs-site.py </dev/null >/dev/null 2>&1 &

BRAIN_MSG=""
BRAIN_QUIET=""
brain_commit() {
if [ -n "$BRAIN_ADD" ]; then
  git add -A -- . ':(exclude)02-projects' >/dev/null 2>&1
else
  git add -A >/dev/null 2>&1
fi
git diff --cached --quiet 2>&1 && return 0   # nothing staged → nothing to do

FILES=$(git diff --cached --name-only | wc -l | tr -d ' ')

# In a brain that pulls from a template, note template-owned files in this commit. A warning only.
OWNED=""
if [ -f ./brain.env ] && [ -f ./template-files.sh ] && git remote get-url template >/dev/null 2>&1; then
  OWNED=$(sh ./template-files.sh --staged 2>/dev/null)
fi

# Areas touched, most specific label that is still short:
#   02-projects/<main>/...  -> <main>
#   01-daily/...            -> daily        05-weekly/... -> weekly
#   00-inbox/...            -> inbox        03-knowledge/... -> knowledge
#   .agents|.claude/...     -> skills       anything else -> config
# Cap at 4 names + "+N more". Never character-truncate a list of names —
# that invents names ("weekly" -> "week") and silently drops others.
ALL=$(git diff --cached --name-only | awk -F/ '
  $1=="02-projects" && $2!="" { print $2; next }
  $1=="01-daily"    { print "daily";     next }
  $1=="05-weekly"   { print "weekly";    next }
  $1=="00-inbox"    { print "inbox";     next }
  $1=="03-knowledge"{ print "knowledge"; next }
  $1==".agents" || $1==".claude" { print "skills"; next }
  { print "config" }
' | sort -u)
N=$(printf '%s\n' "$ALL" | grep -c .)
AREAS=$(printf '%s\n' "$ALL" | head -4 | paste -sd, - | sed 's/,/, /g')
[ "$N" -gt 4 ] && AREAS="$AREAS +$((N - 4)) more"

[ -z "$AREAS" ] && AREAS="vault"
if [ "$FILES" -eq 1 ]; then COUNT="1 file"; else COUNT="$FILES files"; fi

if git commit -q -m "vault: $AREAS ($COUNT)" >/dev/null 2>&1; then
  if [ -n "$OWNED" ]; then
    NOWNED=$(printf '%s\n' "$OWNED" | wc -l | tr -d ' ')
    FIRST=$(printf '%s\n' "$OWNED" | head -3 | paste -sd, - | sed 's/,/, /g')
    [ "$NOWNED" -gt 3 ] && FIRST="$FIRST +$((NOWNED - 3)) more"
    BRAIN_MSG="template-owned files changed ($NOWNED): $FIRST — make the change in the template too"
  else
    BRAIN_QUIET=1
  fi
else
  # Commit refused (pre-commit guard, or a hook we could not satisfy). Say so
  # loudly rather than failing silently — silent non-committing is the one
  # outcome worse than a noisy one.
  BRAIN_MSG="auto-commit failed — run ./auto-commit.sh by hand to see why"
fi
}
brain_commit

# One JSON object at most: the shared clone's message first, then the brain's.
MSG=$SHARED_MSG
if [ -n "$BRAIN_MSG" ]; then
  if [ -n "$MSG" ]; then MSG="$MSG · $BRAIN_MSG"; else MSG=$BRAIN_MSG; fi
fi
if [ -n "$MSG" ]; then
  MSG=$(printf '%s' "$MSG" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')
  echo "{\"systemMessage\": \"$MSG\"}"
elif [ -n "$BRAIN_QUIET" ]; then
  echo "{\"suppressOutput\": true}"
fi
exit 0
