# agent-brain

The developer's working memory and the control room of their agent work: notes on every
project, the decisions behind them, the skills agents follow, and the briefs that hand a
settled decision to an unattended agent session in a code repository.

Plain Markdown, opened in Obsidian as a vault and read by agent sessions (Claude Code
first, any tool that reads `AGENTS.md` in principle).

## Start here

- [AGENTS.md](AGENTS.md) — the constitution: layout, read order, project rules, the
  vault ↔ code-repo boundary. Every agent session loads it.
- `AGENTS.local.md` — yours: who you are, your projects, your local rules. It is read right
  after `AGENTS.md` and wins on a conflict.
- [SKILLS.md](SKILLS.md) — what each of the 18 template skills does and when it runs; a brain
  may add its own.
- [CONVENTION.md](_templates/CONVENTION.md) — mains and subs, the frontmatter
  schema, the status vocabulary.

## Layout

| Path | What it holds |
|---|---|
| `00-inbox/` | Raw captures, filed by hand |
| `01-daily/` | Daily notes, `YYYY-MM-DD.md`, written by `/day-log` |
| `02-projects/` | Mains and their subs |
| `_templates/` | The project templates, and `handoff-defaults.yml`, your settings |
| `03-knowledge/` | Permanent reference notes |
| `05-weekly/` | Weekly recaps, `YYYY-WNN.md`, written by `/week-recap` |
| `.agents/skills/` | The canonical skills — edit here |
| `.claude/skills/` | Generated mirror for Claude Code — never edit |
| `.claude/settings.json` | The hooks |
| `AGENTS.md`, `CLAUDE.md` | The rules; `CLAUDE.md` only points to `AGENTS.md` |
| `AGENTS.local.md` | This brain's own rules, projects and owner; the template never ships it |
| `brain.env` | This brain's settings, one `KEY=value` per line, the first one of a key wins; never sourced, no secrets |
| `template.manifest`, `template-files.sh` | The paths the template owns; the script lists them |
| `.githooks/pre-commit` | Checks the skills mirror, and warns on a change to a template-owned file |
| `sync-skills.sh` | Checks the mirror; `--apply` re-copies it |
| `auto-commit.sh` | The Stop hook: commits each session's edits |
| `themes/<name>/` | The HTML theme `HTML_THEME` names: `theme.css`, optional `logo.svg` or `logo.png`; local, optional |
| `reconcile-repos.sh` | Reports each tracked repo's git state; `/week-recap` runs it |

A **main** is one system (an app, a database, a domain); a **sub** is one feature,
incident or investigation inside it, at `02-projects/<main>/subprojects/<sub>/`. Each
main's `_index.md` is generated from its subs' frontmatter by `/rollup`, which runs
`python3 rollup.py` (also usable by hand or from a hook; `--check` lists what would change).

## How it runs

- **Obsidian** is the reader and editor for the notes; `.obsidian/` holds its settings.
- **Agent sessions** start in this directory, load `AGENTS.md`, and act through skills.
- **The Stop hook** (`auto-commit.sh`) runs at the end of every session: it syncs the
  skills mirror, stages everything, and commits as `vault: <areas> (<n> files)`. It never
  pushes the brain; push `main` yourself. When `brain.env` sets `PROJECTS_REMOTE` and the
  projects folder is a clone of a shared repository, the hook first commits that clone,
  pulls by merge and pushes it, and the brain's own commit no longer stages the projects folder.
- **The journaling skills** (`/rollup`, `/day-log`, Mondays `/week-recap`) run from system timers (systemd on Linux and WSL2, launchd on macOS) that
  `./setup.sh --journal y` installs: weekdays 23:30 `/rollup` and `/day-log`, Mondays 06:00 the
  same, then `/week-recap`. By hand otherwise.
- **The handoff kit**, a separate repository
  ([tissarni/handoff-kit](https://github.com/tissarni/handoff-kit)), provides the
  `handoff-launch`, `handoff-orchestrate` and `brief-check` commands, the repo-side skills
  `/handoff-review` and `/handoff-close`, and the watchdog timer. It runs the loop: review,
  revise, run, close, debrief, each a fresh session.

## Sharing projects with a team

A team shares its project notes by making each brain's projects folder (`02-projects`) a clone of
one shared repository. The setting is `PROJECTS_REMOTE` in `brain.env`: the URL, or the absolute
path, of that repository (for example `git@example.invalid:team/projects.git`). Never `~`: it is
read as written. Empty or missing, the folder stays part of the brain, as before.

To switch:

1. Set `PROJECTS_REMOTE=<url>` in `brain.env`.
2. Commit it (`--update` refuses uncommitted tracked changes).
3. Run `./setup.sh --update`.

The `Shared projects` step runs after the template merge. It clones the repository into the
folder, stops tracking the folder in the brain (one commit, `stop tracking the projects folder:
it is now a shared clone`) and writes `/02-projects/` in the brain's own `.git/info/exclude`
(not in `.gitignore`, which the template owns). Run-time files (`*.lock`, `*.tick`, `doc.html`,
and the other patterns of the template's `.gitignore`) go in the clone's own `info/exclude`, so
the team needs no ignore file. Setup never overwrites or deletes a note: it switches a folder that
already holds notes only when its tracked files are identical to the shared repository's, byte
for byte. Run-time files that are ignored stay in place. It stops, changing nothing and exiting 1,
when:

- the folder is a clone of another repository (both URLs are named);
- the folder holds files git does not track (they are listed: the next session end would publish them);
- the tracked files differ from the shared repository's (up to 20 paths are listed);
- the clone fails (bad URL, no access).

So an existing brain must first make the shared repository hold exactly its tracked notes. A new
member whose brain still holds the seeded example runs `./setup.sh --remove-example`, commits,
sets the key, commits, then `./setup.sh --update`. With the key set, setup seeds no example.
A second machine: clone the brain, `git remote add template <public template url>`,
`git remote set-url --push template DISABLED`, then `./setup.sh --update`.

At each session end the hook commits the shared clone, pulls by merge and pushes it. A merge
conflict is aborted and reported. `/sync-resolve` redoes the merge with you: it shows both sides
of each conflicted note with author and commit subject, keeps both by default, writes only what
you approve, regenerates indexes, then pushes. Switching back to a tracked folder is manual.

Team rules go in `AGENTS.md` at the root of the shared repository (so `02-projects/AGENTS.md`):
conventions for everyone's work on the shared notes. Every brain reads it after the
constitution, and each person's `AGENTS.local.md` still wins on a conflict.

## Prerequisites

`setup.sh` checks for these and stops with a fix when one is missing: git, bash 4 or newer,
python3, node, curl, the GNU coreutils, findutils, sed and grep, and pgrep;
flock and setsid (Linux and WSL2 only: on macOS, what uses them falls back to python3 or a
lock directory).
When a package is missing, it offers to install it (with `--yes`, it does): Homebrew on macOS
(which also brings bash 4), the system package manager (`apt-get` or `dnf`) on Linux.

You also need:

- An agent CLI, installed and logged in. Claude Code is the default; setup checks
  `claude auth status`.
- Optional: `gh` or `glab`, for pull requests; Obsidian, to read the notes as a vault.

## Setup on a new host

```
git clone https://github.com/tissarni/agent-brain my-brain
cd my-brain && ./setup.sh
```

`setup.sh` takes a fresh clone to a working brain. On the first run it asks your name, role,
working languages, principles, and code root. A plain rerun **resumes**: personalized identity
and seeds stay intact, the saved code root and backend selection are reused, and previously
declined optional steps are not asked again. Preferences live as non-secret `SETUP_*` keys in
`brain.env`, read as data, never sourced. They are not a completed marker: missing commands,
skills, timer components and hooks are checked and repaired; final checks always run.
On macOS, installed Homebrew GNU tools and modern Bash are activated before dependency checks.

Explicit flags override saved choices. `--name`, `--role`, `--languages` and `--principles`
update only the standard identity fields, preserving personal rules; a custom identity layout
requires manual editing rather than a guessed rewrite. `--code-root` updates the saved root.
With `--yes` setup asks nothing, but **keeps saved choices** rather than resetting to defaults.
Only a first run uses defaults for omitted answers: your git name, `software engineer`, none,
`TDD, SOLID, YAGNI, KISS, DRY` and `~/projects`.
`--backends claude,hermes,devin` picks the agent backends, `--kit <dir>` uses a kit checkout
instead of the revision pinned in `handoff-kit.pin`, and `--remote <name>|none` creates a private
GitHub repository for the brain. The default kit revision is a kit release tag (`v1.1.3`),
which includes the Hermes notes-stage and completion-report compatibility repairs and the
repository merge-policy interface; `HANDOFF_KIT_TAG` also accepts a full commit SHA. Setup
and CI use the same pin.

Three extras are asked, or set by flag: `--linger y|n` keeps your user services running with no
login session, `--telegram y|n` sets up Telegram notifications, and `--journal y|n` installs the
journal timers (`--journal-daily HH:MM`, `--journal-weekly HH:MM`). `--hermes-hooks y|n` answers whether to
register the brain's hooks with hermes (see Backends).

Telegram keeps existing credentials without sending anything. Only `--telegram-test` requests
one test message (it implies `--telegram y`; combining it with `--telegram n` is refused).
`--telegram n` disables this brain's notifications but does not delete the credential file.
Declining journal/linger/hooks means no new installation or reconciliation, not uninstalling
existing host-wide components. A saved `y` is consent to repair missing/outdated components.
Older installations without saved decisions reuse discoverable configuration; an optional
choice that cannot be inferred safely is asked once. No template merge is needed to configure Telegram.

**Update.** `./setup.sh --update` merges the template's latest into the brain, never rebases,
and re-runs the idempotent steps. Only a recognized upstream template `origin` becomes the
`template` remote, with its push URL set to `DISABLED`; an existing personal remote is kept.
This is a template fetch/merge operation, not a Telegram-only shortcut. Commit your changes first. It lists the
template-owned files you changed locally, since those may conflict; a conflict stops with
`git merge --abort` as the way back.

The first update of a brain made before the templates moved to `_templates/` at the brain
root stops once, on a `file location` conflict about `02-projects/_templates/handoff-defaults.yml`.
Finish it with `git add _templates`, then `git commit --no-edit`, then `./setup.sh --update`
again; your settings file is then `_templates/handoff-defaults.yml`. `git merge --abort` goes
back. Finish or abort the merge before opening an agent session in the brain: the session-end
hook commits with `git add -A`. `setup.sh` refuses to go on while a file is left in
`02-projects/_templates/`.

**Second machine, shared projects.** A clone of an existing brain has no `template` remote
(only a clone of the public template gets one). Add it, then update:
`git remote add template <public template url>`, `git remote set-url --push template DISABLED`,
`./setup.sh --update`. With `PROJECTS_REMOTE` set, that clones the projects folder; see
[Sharing projects with a team](#sharing-projects-with-a-team).

**Setup acceptance.** The first command is now `./setup-check.sh`, not a coding exercise.
The old `02-projects/example/` and `agent-brain-demo` seeds remain for compatibility;
the checker never reads, resets or deletes an existing demo or project. Updates do not
overwrite existing seeded notes. `./setup.sh --remove-example` remains the legacy cleanup
command; it is not needed to run acceptance checks.

**Platforms.** Linux, WSL2 and macOS. On macOS, setup installs bash 4 and the GNU tools
through Homebrew when they are missing.

## Check your setup

```sh
./setup-check.sh                  # free, deterministic; also run at the end of setup
./setup-check.sh --json           # machine-readable scoped results
./setup-check.sh --live --keep    # EXPLICIT opt-in: uses model quota / may be billed
./setup-check.sh --live --backend hermes --model <supported-model> --keep
```

The free checks verify brain configuration, executable discovery, a fresh local Git
fixture and Python baseline tests, `brief-check`, and the real launcher's `--dry-run`.
They block real backend execution. The pinned Devin launcher probes auth even during
dry-run: the checker supplies an explicitly offline stub for that prerequisite, never
the real auth command. This proves parser/config resolution, **not authentication**.
A successful free run exits 0 but
prints **live handoff: NOT TESTED**; this is not end-to-end PASS. Missing prerequisites
or malformed configured integrations exit 1. Usage errors exit 2.

Backend registration checks are read-only and selected-backend-specific:

- **Claude:** reads only the brain's `.claude/settings.json` and optional
  `settings.local.json`; checks context, Bash guard and auto-commit event/command/
  matcher bindings and script files. Disabled hooks, malformed settings or a local
  event override lacking the expected registration fail conservatively. User/global
  policy and actual hook execution remain **NOT TESTED**.
- **Hermes:** the pinned kit uses `review`, `run`, `close`, and `default` for notes
  stages, regardless of the interactive profile. For those exact profiles the checker
  verifies config-file presence, `hermes -p <profile> config path` binding, role
  `SOUL.md` role/protocol clauses (including the exact review output block) and the
  selected `model` object via `config get --json --raw`. The model must also equal
  the literal `model.default` read by the pinned launcher's parser; quoted/commented
  scalars or a redirected CLI that disagree with that parser fail rather than
  certifying a different model. Customized SOUL prose is preserved, but removing
  required protocol clauses fails. This is static contract presence, not a semantic
  audit of every customized instruction.
  A nonempty default model is required; provider can be omitted for auto-selection.
  No credentials are read. Optional brain hooks belong to **default only**, as in
  setup: event lists are queried read-only; commands, matcher, scripts and exact
  script-mtime approvals in `shell-hooks-allowlist.json` must agree. An absent pair
  is **NOT CONFIGURED**, not failure; a partially registered pair fails. No role
  profile is required to carry these brain-only hooks. Unsupported/failed config
  queries are **NOT TESTED**, not PASS; missing/malformed required files or values fail.
- **Devin:** has no kit role-profile contract; configuration support is explicitly
  **NOT TESTED**, never a fabricated profile PASS.

These checks do not execute hook commands or authenticate. Registration PASS proves
neither provider reachability nor semantic correctness of customized role instructions.
Paths follow the pinned kit's `$HOME/.hermes` contract; a CLI redirected to a different
profile/config root fails binding verification rather than silently auditing it.
Config values, command output and exceptions are not printed. The only backend CLI
operations in free mode are the bounded Hermes `config path/get` queries above.

`--live` uses the installed launcher for review → revise → run → close → debrief.
Every invocation creates unique private directories under `TMPDIR` (or the OS temp
directory): disposable notes, a tiny code repo and its local bare origin. The version
flag is merely the canary's test change, not a task for your real project. No external
push or PR is needed or permitted. Git transport is restricted to local files and
forge/service command shims refuse PRs or timer activation. The kit's hooks and config
are written under a disposable HOME; only the backend CLI runs with its original HOME
to use its existing authentication/profiles. No installation or model-default changes
are made. This is **working-directory isolation, not an OS security sandbox**: only
run a trusted installed launcher/backend. Models retain their usual tool permissions.

PASS requires more than launcher exit 0 or a model's report: structured review and
clean revise gate, completion and close-audit blocks, successful launcher done-when
results, debrief and `handoff: closed`, a new Git commit descended from the baseline,
exactly the expected code/test files changed, unchanged original tests, new regression
coverage, a clean tree, and fresh independent tests and behavior probes. Missing,
malformed or symlink artifacts, skipped stages, failed auth, unsupported models and
nonzero launcher exits fail. No fallback model is selected. The check is deliberately
stricter than the launcher's acceptance of a PARTIAL completion report.

The pinned kit may still demand a forge PR even with a local origin. Such a blocked
canary is **FAIL**, not a pretend success; inspect retained artifacts. `--timeout 1800`
is the default whole-loop deadline; timed-out process groups are killed. Fixtures are
removed by default. `--keep` copies evidence to a private directory and prints its path;
logs can contain sensitive model output, so do not publish them unredacted.

Telegram and journal are reported independently as **NOT CONFIGURED**, **FAIL** (invalid
or incomplete configuration), or configuration-only **PASS** plus delivery/execution
**NOT TESTED**. No token is printed, Telegram message sent, journal job run, or timer
enabled by the checker, even with `--live`. A config-file PASS proves neither credentials
nor service health. Setup's `--yes --telegram y` saves configuration but no longer sends
a test message without an interactive confirmation. Existing explicit journal setup
flags keep their behavior; the acceptance checker itself never activates them.

Offline tests: `bash tests/setup-acceptance.sh`. These use executable fakes and genuine
local Git/Python checks; they do **not** prove a paid live run or macOS runtime success.

## Backends

`claude` is the default. `--backends claude,hermes,devin` picks others, and `DEFAULT_BACKEND`
in `brain.env` is the backend each skill offers by default.

Setup asks whether to register the Bash guard and the auto-commit as hermes hooks, but only
when hermes is a chosen backend, is installed, and `~/.hermes` exists. The answer defaults to
No, so pressing Enter leaves hermes unguarded; `--yes` or `--hermes-hooks y` registers without
asking. Registering writes the default profile (`~/.hermes/config.yaml`) and records the
consent in `~/.hermes/shell-hooks-allowlist.json`.
The hooks live in the default profile only (other profiles, `-p <name>`, are not guarded), and
both act only in a hermes session started in the brain or below it, or with `--in`:
`terminal.cwd` and gateway sessions are not covered. Running `hermes hooks doctor` or
`hermes hooks test` from the brain fires the allowlisted hooks there, so it commits whatever is
dirty. `--hermes-hooks y|n` answers the question. An existing brain first runs
`./setup.sh --update` (its old `setup.sh` rejects the new flag), then
`./setup.sh --update --hermes-hooks y` to register them later. `hermes hooks revoke '<command>'`
withdraws one. `--update` refreshes the recorded script times, which re-approves a guard or
auto-commit that a template update changed. The context guard runs only under Claude Code.
Under devin, run `sh ./auto-commit.sh` by hand after a session (the file is not executable, and
every caller runs it through `sh`). The journal runner commits after its own runs.

## The docs site

The Stop hook rebuilds an HTML mirror of the brain outside the repo, at `DOCS_SITE_DIR` in
`brain.env`, or by default `~/.local/share/<brain directory name>-docs/site`. Serve that
folder, never the brain's root. For a clone named `my-brain`:

```
python3 -m http.server --directory ~/.local/share/my-brain-docs/site 8000
```

## Changing a skill

1. Edit `.agents/skills/<name>/SKILL.md` — never the `.claude/skills/` copy.
2. `sh sync-skills.sh --apply`, then `sh sync-skills.sh` must print `in sync — <n> skills`.
3. Update the skill's section and summary row in [SKILLS.md](SKILLS.md).
4. A rule only this brain needs goes under `### /<skill>` in `AGENTS.local.md` § Local
   rules instead, applied as that skill's last step.
5. A change to a template-owned file (`./template-files.sh` lists them) must also land in the
   template, or the next template update conflicts.
6. A skill that runs unattended (`/debrief`, `/handoff-revise`, `/rollup`, `/day-log`,
   `/week-recap`) has nobody watching: change only what you mean to change.

Never use `sync-skills.sh --force`: it mirrors anyway, discarding edits made in the
mirror.

## Publish guard

A brain writes briefs, commits and PR texts for your code repositories. When one of them is public,
any private name in that text (a client, a colleague, a host, an employer) is public for good: a
pushed commit stays fetchable by its hash, a PR text keeps its old revisions, and a word in a PR
title ends up in the squash commit. `publish-guard.sh` refuses such text before it leaves. It is
opt-in, one command per public clone:

```bash
./publish-guard.sh install <clone>
```

That writes the clone's `pre-push` hook (shared by its worktrees) and links `publish-guard` into
`~/.local/bin`. The hook checks what a push adds: commit messages, author and committer, paths,
file contents (binary too), branch and tag names. `install` refuses, writing nothing, when the
list has no pattern, when `core.hooksPath` is set (git would then ignore the hook), when the clone
already has another `pre-push` hook (it never overwrites or chains one), or when `publish-guard` in
`~/.local/bin` is something else. `./publish-guard.sh guarded <repo>` exits 0 when a repo's hook
runs the gate, 1 when not, 2 when it is not a repository.

**The list.** `publish-guard.patterns` in the brain root holds one extended regex per line, matched
case-insensitively; blank lines and `#` lines are ignored. `install` creates it with a header and no
pattern, and refuses until you add one. The brain owns it and commits it like a note; the template
never holds a real list, and it never goes into a public repository. `PUBLISH_GUARD_PATTERNS`
points elsewhere. A missing, empty or invalid list refuses rather than passes.

**Four audits**, each printing `where: matched words` and exiting 1 on a hit:

- `history <repo> [<rev>...]`: every commit reachable from the revs, default every ref.
- `tree <dir>`: every file under a directory, contents and names.
- `files <file>...`: plain files, such as a brief or a PR body before it is sent.
- `github <owner/repo>`: issue, PR, review and release texts, branch and tag names, description
  (needs `gh`).

Set `PUBLISH_GUARD_WHERE_ONLY=1` in a public CI log: locations print with any matching part replaced
by `[hidden]`, never the words.

This repository audits its own GitHub texts and history with `.github/workflows/publish-guard.yml`,
on every PR event (a title or body edit included) and every push to `main`. The list comes from the
Actions secret `PUBLISH_GUARD_LIST`; without it the audit skips. The log shows where a hit is, never
the word. Copy the workflow for a public repository of your own.

On macOS the script needs GNU grep, GNU sed and bash 4.2 or later:
`brew install grep gnu-sed bash`. It finds GNU grep as `ggrep`, then `grep`, and refuses without it.
Tests: `bash tests/publish-guard.sh`.

## Privacy

A brain holds its owner's notes, so keep its repository private. Template-owned files hold no
person's, company's or host's name: those go in `AGENTS.local.md`, `brain.env` or local files.

## License

MIT, see [LICENSE](LICENSE).
