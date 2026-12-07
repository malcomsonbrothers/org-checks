# org-checks

Checks that every Malcomson Brothers repository must pass. This repository is
public on purpose: the checks need no secrets, and a public repository can be
read by any workflow in the organisation. Nothing here may ever need a secret.

The checks are enforced by an organisation ruleset whose "Require workflows to
pass" rule points at a workflow in this repository at a pinned commit. There
is nothing to adopt and no caller file: the check runs on every pull request
in every organisation repository, in the context of that repository.

## File lengths

Required workflow: `.github/workflows/file-lengths.yml`. It always enforces:
any violation fails the pull request.

### Limits

The organisation limits are fixed in `scripts/check-file-lengths.sh`, and no
repository can change them:

- 600 lines: `rs svelte ts tsx js jsx mjs cjs mts cts py pyw pyi css scss
  sass swift go kt kts`
- 250 lines: `sh bash zsh ksh bats sql`

A file's extension is the text after its last dot, in any case, ignoring
leading dots (`.eslintrc.js` is `js`, `BIG.PY` is `py`, `.bashrc` has none).
A file with no extension, or one outside the lists above, whose shebang runs
a covered language takes that language's limit, even where `.file-lengths`
sets a limit for its extension:

- 250 lines: `sh bash zsh dash ash ksh mksh bats`
- 600 lines: `python pypy uv` (`uv run --script`), `node nodejs bun zx`,
  `deno ts-node tsx`, `swift`, `kotlin`

Version suffixes are dropped (`python3.12` is `python`), and `env` with its
options and assignments, `npx`, `bunx` and `run` are looked through, so
`#!/usr/bin/env -S python3 -I` and `#!/usr/bin/env -S npx tsx` both count.
Interpreters of languages without an organisation limit (perl, ruby and so
on) leave a file unlimited. A carriage return on its own ends a line, as a
newline does; CRLF counts once.

### `.file-lengths`

The check never skips. Without a `.file-lengths` file at the repository root
it applies the organisation limits with nothing exempt. A repository's
`.file-lengths` may add, one per line (`#` starts a comment):

- `limit <max lines> <extensions...>` for file types the organisation limits
  do not cover (a line naming a covered extension is an error)
- `exempt <glob>` for generated or vendored paths: `*` is one path segment,
  `**` any depth, every other character literal, so
  `web/src/routes/[id]/**` works
- `baseline <path> <lines>` for grandfathered oversized files. Each row must
  equal the file's real length. The pre-commit hook lowers a row (and stages
  `.file-lengths`) when its file shrinks, and drops it once the file is
  within the limit or deleted.

`.file-lengths` may only shrink against the pull request base. A new or
raised `baseline`, `exempt` or `limit` line fails unless a reviewer adds the
`file-lengths-exception` label to the pull request and then re-runs the
failed check (or closes and reopens the pull request). Required workflows
do not re-run on label changes, and a re-run replays the original event, so
every label-gated check (file lengths, commit size, no-binaries, commit count) reads the pull request's current labels through
the API instead of the event. That also catches labels added just after
the pull request opened, as `gh pr create --label` does.

A sync is a pull request whose head branch is the repository's own default
branch (not a fork's) and whose head brings in the tip of the default
branch when its base does not have it yet, such as `master` into
`<project>/staging`. A feature branch that merged the default branch is
not a sync. In a sync, a line the default branch tip already has,
at that value or higher, also counts as old: it passed there. In any other
pull request only the base counts, so a row the base has lowered cannot
grow back to the default branch's value without the label. Telling a sync
apart needs history, so the job fetches full history only when the head
is this repository's own default branch and the base is another branch;
a shallow clone never counts as a sync.

### Fixing a pull request that fails on files that were already oversized

Run this at the repository root, commit `.file-lengths`, and ask a reviewer
to label the pull request `file-lengths-exception`, then close and reopen
the pull request so the check re-runs with the label:

```sh
curl -fsSL https://raw.githubusercontent.com/malcomsonbrothers/org-checks/master/scripts/check-file-lengths.sh |
  bash -s -- --print-baseline >> .file-lengths
```

It prints a `baseline <path> <lines>` row for every oversized file that is
not exempt, at its current length. It also prints rows for files already in
`.file-lengths`, so delete any existing `baseline` rows first. Add `exempt`
and `limit` lines before running it.

### Local git hooks (optional)

Copy `scripts/check-file-lengths.sh` and `.githooks/` from this repository
into the same paths in your repository, then once per clone:

```sh
git config core.hooksPath .githooks
```

Pre-commit checks the staged content; pre-push checks the files changed in
the commits being pushed (a new branch from its merge-base with the default
branch).

## Crate tokens

Required workflow: `.github/workflows/crate-tokens.yml`. Like the file length
check it always enforces.

Every unit stays within 50,000 Claude tokens of hand-written source,
measured as tiktoken `o200k_base` tokens x 1.5, rounded up. The check finds
units in any repository on its own:

- every Cargo package: a directory whose `Cargo.toml` has a `[package]`
  table (a virtual workspace manifest is not a unit)
- every JS/TS package: a directory with a `package.json`, unless that
  manifest only lists workspaces (it has a `workspaces` field or sits beside
  `pnpm-workspace.yaml`)

A unit is `.` when it is the repository root. Each tracked or untracked,
non-ignored file counts towards the deepest unit that contains it; files
outside every unit count towards nothing. These are never counted:
lockfiles, `*.d.ts`, source maps, `*.min.js` and `*.min.css`, `*.snap`,
SVGs, OpenAPI and Swagger documents (`openapi*.json`, `swagger*.yaml` and
so on), the org-vendored `.githooks/org/`, anything under `target`, `node_modules`, `dist`, `build`,
`.svelte-kit`, `.next`, `.nuxt`, `.turbo`, `coverage`, `.sqlx` or `openapi`
directories, files that say `@generated` or `DO NOT EDIT` in their first
kilobyte, binaries, symlinks and submodules.

Database migrations are never counted either, whether old or new. A
migration is a file whose name ends in `.sql` (in any case) with a
directory named exactly `migrations` or `migrate` somewhere above it. That
covers the layouts in the organisation (sqlx `crates/<c>/migrations/*.sql`
and `backend/crates/data/db/migrations/*.up.sql` / `*.down.sql`, plain
top-level `migrations/*.sql`) and the usual SQL tools elsewhere: goose,
dbmate, Prisma (`prisma/migrations/<id>/migration.sql`) and Drizzle when
its output folder is `migrations`. Everything else still counts:

- a `.sql` file outside such a directory (queries, seeds, scripts)
- any other file inside one, such as `.rs`, `.ts` or `.py`. Migrations
  written in a general-purpose language (Alembic `versions/*.py`, Rails
  `db/migrate/*.rb`, TypeScript migration classes) are ordinary code that
  can hold any logic, so they stay in the budget. No repository in the
  organisation uses one today.

`--report` lists the tokens left out per unit in its `migrations` column,
and `--help` prints the rule. The file length check is unchanged: every new
migration keeps the 250-line SQL limit, and oversized old ones stay
grandfathered by their `.file-lengths` baseline rows.

### `.crate-tokens`

Without a `.crate-tokens` file at the repository root every unit gets the
limit with nothing exempt. Existing files contain one directive per line
(`#` starts a comment):

- `exempt <glob>` for generated or vendored paths, with the same glob
  syntax as `.file-lengths`
- `baseline <unit> <tokens>` for an existing grandfathered unit, with `.`
  naming the repository root. Paths must be canonical repository-relative
  paths, without absolute paths, empty segments or `.` / `..` segments.

**No new or raised baseline row, and no new exemption, is permitted.**
There is no label or environment-variable bypass. The one exception is a
sync (as defined under [`.file-lengths`](#file-lengths-1)): a pull request whose head is the repository's
own default branch, not a fork's, into a base that lacks its tip. There, a
line the default branch tip already has, at that value or lower, passed
there and counts as accepted; anything new or higher still fails, and
touched units must still shrink. Every other pull request, including
feature and release pull requests and forks, compares with the base only.
Telling a sync apart needs full history, so the job fetches it when the
head is this repository's default branch and the config changed.
Units without a row must be at most 50,000 tokens: split oversized code,
never add an allowance. Moving a row between config files is an addition.
Config files themselves are excluded from measurement.

**Touch it, split it.** For every unit with a row on the current base whose
measured source changes, a new count above 50,000 must be strictly below
both its measured base count and its base row, with the row ratcheted to
the exact new count. At or below 50,000, remove the row; no further shrinkage
is required. A deleted unit must lose its row. Lockfile-only, migration-only
and exempt/generated-only changes are not touches. Mode-only changes to
measured files are touches. Ownership changes are checked in both trees, so
moving source between units does not hide a touch. Untouched grandfathered
units still pass within their existing budget. Touched units at or above
40,000 (80%) print `[WARN]` with their headroom, which CI shows as a warning
annotation; warnings alone exit successfully.

A proposed new row also undergoes an accepted-history check: one config-only
history walk over the current protected base and trusted default branch,
then one batched blob read. A path that appeared in any accepted root or
project config cannot regain an allowance after removal or relocation.
The pull request's own new commits are not accepted history. Full history
is fetched only when a config-only preflight finds a candidate addition;
incomplete, filtered or unavailable history fails closed. History never
authorises a first allowance: all additions are refused regardless.

### Checking locally and fixing a failure

Split the named unit and lower or remove its existing row as required.
With [uv](https://docs.astral.sh/uv/) installed, from a clone:

```sh
scripts/check-crate-tokens.sh --report
scripts/check-crate-tokens.sh --ci origin/main
scripts/check-crate-tokens.sh --range origin/main HEAD crates/example web/app
```

`--ci BASE` checks the committed HEAD against BASE, measuring every head
unit and additionally the touched grandfathered base units. CI uses the
merge commit's first parent, not the event's potentially stale base SHA.
`--range BASE TIP UNIT...` applies the same verdict to explicitly selected
units in two immutable trees, independent of the index and working tree.
Its caller must supply the union of old and new owning units, including
ownership transfers. It reads manifests and source only within those
units and their ancestor manifests; config policy is checked globally.

The engine exports `unit_verdict(count, row=None, *, old_count=None,
old_row=None, touched=False, exists=True)`, returning `(failures, warnings)`
as lists of messages, and `check_range(base, tip="HEAD", units=None)`,
returning `(counts, failures, warnings)`, with raw unit paths as count keys.
This is the policy used by both release and hook callers. Counts are Claude
tokens, not raw tokeniser counts; callers must also compare configs to reject
additions and raises.

Legacy staged adapters can still override `config_names` with a zero-argument
callable. Immutable config enumeration does not use that override. `measure`
keeps control characters escaped in its keys by default, as those adapters
expect; `measure(..., raw_keys=True)` preserves raw identities for immutable
range checks, including paths that look like escaped names.

`--history-needed BASE [TIP]` is a config-only preflight: exit 3 requires
complete accepted history, exit 0 needs none, other exits are failures.

With no mode the engine measures tracked and untracked, non-ignored working
files. `--report` lists counts, largest first, and excluded migration tokens.
`--print-baseline` remains a diagnostic export only, not permission to add
rows. `scripts/check-crate-tokens.sh` runs the self-contained Python engine
through uv, downloading it from this repository's `master` only when no
local engine is available.

## Commit size

Required workflow: `.github/workflows/commit-size.yml`. Like the file length
check it always enforces.

It refuses commits too large to review. Every commit in the pull request
(base..head) may change at most 1,000 lines: additions plus deletions, with
renames detected so a pure move counts nothing. Each commit is measured,
not the pull request total, so a promotion pull request made of reviewable
slices passes while a squash of the same work fails. A failure names each
oversized commit, its size and the limit.

- A pure deletion counts 0: a commit whose every changed path is deleted
  (text, binary or submodule), so removing a project needs no label. One
  other change beside the deletions, even a rename, mode change or
  submodule bump with no added lines, makes it an ordinary commit, counted
  in full as before.
- Never counted where its manifest sits beside it in the commit (at any
  depth): `Cargo.lock` (`Cargo.toml`), `bun.lock`, `package-lock.json`,
  `pnpm-lock.yaml`, `yarn.lock` (`package.json`) and `uv.lock`
  (`pyproject.toml`). A lockfile name without its manifest counts.
- A file renamed out of an exempt path into a counted one counts in full.
- Binaries are what git calls binary (a NUL byte in the first 8,000 bytes)
  with the pull request's `.gitattributes` ignored, so attributes cannot
  hide text. A binary `png jpg jpeg gif webp avif ico woff woff2 ttf otf
  pdf mp4 webm wasm jar so zip gz tar` file is exempt; any other binary
  counts the larger of its lines and one line per 40 bytes. Deleting a
  binary, or renaming it unchanged, counts nothing.
- A merge commit counts what it adds beyond an automatic merge of its
  parents (`git show --remerge-diff`): a clean merge counts nothing, a
  conflict resolution or extra change counts. Octopus merges (three or
  more parents) fail; merge the branches one at a time.
- A changed path containing a newline or a tab fails the commit.
- Promotions: in a pull request from the repository's own `staging`
  branch (not a fork's) into the default branch, commits already on
  `origin/staging` are skipped, because they passed this check on their
  way into staging. The same holds for `<project>/staging` when the base
  has a `projects/<project>/` folder; any other `<x>/staging` is checked
  in full.
- Any pull request skips commits already on the default branch: they
  passed this check in their own pull request, some with the label. So a
  pull request that brings the default branch into `<project>/staging` (a
  sync) measures only what the sync itself adds, such as a conflict
  resolution in its merge commit.
- If the base branch is force-pushed while a pull request is open, commits
  that left the base become part of base..head and are measured again;
  rebase the pull request onto the new base.

The job fetches the full history of the pull request into a fresh clone
(see "How the checks fetch the pull request" below).

### `.commit-size`

Without a `.commit-size` file at the repository root the limit applies with
only the lockfiles exempt. A repository's `.commit-size`, read at the pull
request head, may add, one per line (`#` starts a comment):

- `exempt <glob>` for generated or vendored paths, with the same glob
  syntax as `.file-lengths`

`.commit-size` may only shrink against the pull request base, and in a
sync (see `.file-lengths`) also against the default branch tip, whose lines
passed there. A new `exempt` line fails unless a reviewer adds the
`commit-size-exception` label to the pull request and then closes and
reopens it. The label also
allows oversized commits, for the rare change that cannot be split.

### Fixing a pull request that fails

Split each named commit (`git rebase -i`, mark it `edit`, then
`git reset HEAD~` and commit it again in parts), or exempt generated
paths in `.commit-size`. To check locally before pushing, from a clone
of this repository or a copy of `scripts/check-commit-size.sh`:

```sh
scripts/check-commit-size.sh origin/main HEAD
```

## No binaries

Candidate required workflow: `.github/workflows/no-binaries.yml`
(no credentials). Adding it to the organisation ruleset is
an owner step. Binaries do not belong in git, and neither
do media, 3D and Blender files, model weights, archives, compiled code,
databases, documents, secrets or junk. User-facing assets go to R2 and are
loaded from the CDN, test fixtures go to the local test corpus, secrets go
to SSM, and build output goes in `.gitignore`. Favicons and app icons are
the exception.

It checks every commit from the base to the pull request head, as the
commit size check does, so files already in the repository never fail it
and a file added in one commit and deleted in the next still fails (rebase
merges keep every commit). Commits already on the default branch are
skipped, and a merge counts only files that differ from every parent. Every
added, modified, copied or renamed file (renames detected, so a move counts
at its new path) fails when:

1. it is binary: a NUL byte in its first 8 KB (git's own test, with
   `.gitattributes` ignored), or media by its first bytes whatever its
   extension (magics that are plain ASCII, such as `ID3` or `GIF8`, only
   count in a file with a NUL byte, so text may start with them), or any
   Git LFS pointer
2. its name or a folder above it is on the org lists, even when the file is
   text or an LFS pointer: media, Blender and 3D (with `.blend1` to
   `.blend32` backups and autosaves), Blender caches and textures, model
   weights, archives, compiled code, databases, office documents and PDF,
   secrets (keys, `.env` and `.env.*` but not `.env.example`, Terraform
   state, and `.npmrc` or `.pypirc` holding a literal token), junk
   (`.DS_Store`, `.orig`, `.bak`, `*~` and so on), fonts, files under
   `node_modules`, `__pycache__`, `.venv`, `.svelte-kit` or `.terraform`
   at any depth, and under `target`, `dist` or `build` at the repository
   root or a `projects/<p>/` root only (deeper down they are ordinary
   source folders, such as `crates/build`)
3. it is over 1 MB, of any kind
4. it is an SVG over 20 KB

The lists are data, in `scripts/lists/no-binaries.txt`: extend one by
adding a line (the file's header gives the format). Fonts are binary and
are not allowed by default; a repository that ships them lists them.

Favicons and app icons up to 64 KB pass without config when their content
is an image or plain SVG (so an MP3 named `icon-x.png` still fails): images
named `favicon.*`, `apple-touch-icon*`, `apple-icon*`, `icon.*`, `icon-*`,
`android-chrome-*` or `mstile-*`, any `.ico`, and images in an
`.appiconset` folder. Deleting a file, or changing only its mode, counts
nothing. A token found in `.npmrc` or `.pypirc` is never printed; the
failure names the file only.

### `.binary-allow`

Anything else needs a row in `.binary-allow` at the repository root (or
`projects/<p>/.binary-allow`, relative to its folder), read at the pull
request head, one per line (`#` starts a comment), with the same glob
syntax as `.file-lengths` and a short reason:

- `allow <glob> <reason>`: the path may be anything above, for example
  `allow web/static/fonts/*.woff2 brand fonts`
- `exempt <glob> <reason>`: a generated text file may be over 1 MB, for
  example `exempt openapi/*.json generated OpenAPI documents`

`.binary-allow` may only shrink against the pull request base, and in a
sync (see `.file-lengths`) also against the default branch tip, whose rows
passed there. In any other pull request only the base counts. A new row
fails unless a reviewer adds the `binary-exception` label to the pull
request and then closes and reopens it. The label allows new rows only,
never a file without a row, so every binary in a repository names its
reason.

### Fixing a pull request that fails

Move the file where it belongs and load it from there; delete junk and
build output and add them to `.gitignore`; remove a committed secret and
rotate it (deleting it does not unpublish it). If a file truly must live in
the repository, add a row and ask for the label. To check locally before
pushing, from a clone of this repository (or a copy of
`scripts/check-binaries.sh`, which fetches the lists from master when they
are not beside it; it needs bash, git, awk, od and grep):

```sh
scripts/check-binaries.sh origin/main HEAD
```

## No stubs

Required workflow: `.github/workflows/no-stubs.yml` (no credentials),
pinned in org ruleset 24585672.
Skeletons with stubs belong on swarm and item branches. On a pull request
into the default branch, `staging` or `<project>/staging` (one folder
segment) it fails while any file of the merge commit holds a stub, because
testers and agents' end-to-end runs use staging and a stub that panics
there is an outage. A pull request into any other branch passes without
checking. The stubs, fixed in `scripts/check-no-stubs.sh`:

- a Rust `todo!(` or `unimplemented!(` call (also with `[` or `{`, or a
  space before the bracket) in a `.rs` file. A match after `//` or `/*` on
  its line is a comment that only names the macro, such as a doc saying
  "use `todo!()`", and passes
- the marker `TODO-STUB` in any text file except Markdown (`md`,
  `markdown`, `mdx`), where docs describe it. It is how other languages
  mark a stub, for example `throw new Error("TODO-STUB: ...")`

Python's `NotImplementedError`, `TODO` comments and the word todo are not
stubs: they have legitimate uses. Binaries (a NUL byte, as `grep -I`
decides), symlinks and submodules are skipped. The whole tree is checked,
not just the pull request's changes, so a stub already on a branch fails
every later pull request into it until it is implemented.

There are no exceptions: no exemption file and no exception label, because
agents that can add an exemption use it and never clear it.

### Fixing a pull request that fails

Implement each stub the failure names, or keep the work on its swarm or
item branch until it is done. To check locally before pushing, run this
anywhere in your repository (it needs bash, git, grep, awk and xargs):

```sh
curl -fsSL https://raw.githubusercontent.com/malcomsonbrothers/org-checks/master/scripts/check-no-stubs.sh | bash
```

## Pull request titles

Candidate required workflow: `.github/workflows/pr-title.yml`. It is not in
any ruleset yet. It fails unless the pull request title is a Conventional
Commit subject, `type(scope)!: summary` with the scope and `!` optional:

- types: `feat fix docs style refactor perf test build ci chore revert`
- scope: lower-case letters, digits and `. _ / , -`, e.g. `feat(web,api): ...`
- revert with `revert: ...`, not git's `Revert "..."`

This is the pattern the organisation commit-message rulesets apply to
commits on default branches and `staging`, so a squash merge that takes the
title as its commit subject passes them as well.

Required workflows only run on `opened`, `synchronize` and `reopened`, not
on `edited`, and a re-run replays the original event. The job therefore
reads the current title through the API. To fix a failure, edit the title,
then re-run the failed check (or close and reopen the pull request).

The workflow embeds `scripts/check-pr-title.sh` in the same way as the file
length check; `scripts/check-pr-title.test.sh` fails while the two differ.

## Path collisions

Candidate required workflow: `.github/workflows/path-collisions.yml`. It is
not in any ruleset yet. It fails when two tracked paths in the pull request's
merge commit differ only in case or Unicode normalisation, so a head that
is fine alone still fails if it collides with the base: `Foo/x` beside `foo/y`, a
file `A` beside a directory `a/`, or NFC and NFD spellings of `café`. Every
path and each parent directory is case-folded (one character at a time, so `ß` stays apart from `SS`) plus NFC, and each
colliding group is listed once, at its shallowest level. Such paths share
one name on macOS (case and normalisation) and Windows (case only), so a
clone there silently loses files. Rename
all but one name in each group. To check a clone locally (it needs python3):

```sh
curl -fsSL https://raw.githubusercontent.com/malcomsonbrothers/org-checks/master/scripts/check-path-collisions.sh | bash
```

The workflow embeds `scripts/check-path-collisions.sh` in the same way as
the file length check; `scripts/check-path-collisions.test.sh` fails while
the two differ.

## Commit count

Candidate required workflow: `.github/workflows/commit-count.yml`.
It is not in any ruleset yet. A pull request into the
default branch, `staging` or `<project>/staging` may hold at most 95 commits: GitHub will not
rebase-merge many more (about 100 work, 300 do not), and releases are never
squashed. Release more often or split the pull request. The
`commit-count-exception` label allows more; close and reopen the pull
request after adding it.

## Org hooks

Candidate required workflow: `.github/workflows/org-hooks.yml`.
It is not in any ruleset yet. On pull requests into the
default branch, `staging` or `<project>/staging`, every repository must ship
`.githooks/org/pre-push-guards.sh` identical to this repository's
`scripts/hooks/pre-push-guards.sh`, and an executable `.githooks/pre-push`
that calls it. To install or update, at the repository root, then commit
`.githooks`:

```sh
curl -fsSL https://raw.githubusercontent.com/malcomsonbrothers/org-checks/master/scripts/install-hooks.sh | bash
git config core.hooksPath .githooks   # once per clone
```

The guard is local only, so the swarm never waits for CI. A push to
`swarm/run` counts the non-merge commits `origin/staging` (else the default
branch) lacks, made since its newest release was committed: the newest
non-merge commit on its first-parent chain, so a sync merge of the default
branch into staging is not a release, and what it brought in is not counted. This assumes releases land as rebase
merges: a release landed as a merge commit, or a slice touching nothing under
`projects/<project>/`, makes it overcount. From 80 it warns, from 150 it
refuses the push. Cut a staging release to clear it, and `git fetch` if
`origin/staging` is stale. A repository's `.release-guard` may only lower
the thresholds, with `warn <n>` and `refuse <n>` lines. A push to
`<project>/swarm/run` counts against `origin/<project>/staging` the same
way when the pushed commit has a `projects/<project>/` folder (its newest
release being the newest such commit touching `projects/<project>/`), and
`projects/<project>/.release-guard` may lower its thresholds too. In a
repository without `projects/` the check also accepts the previous guard
(`GUARD_BLOB_PREVIOUS`, until the next pin bump after 2026-11-05), which
guards it the same way but also counts commits a sync of the default branch brought in; otherwise every repository must reinstall when the
guard changes here and the ruleset pin moves. After changing `scripts/hooks/pre-push-guards.sh`, update
`GUARD_BLOB` in `org-hooks.yml` and run `scripts/install-hooks.sh` here;
`scripts/check-org-hooks-pin.sh` fails until both match.

## Monorepos

A repository holding several projects keeps each under `projects/<project>/`
(letters, digits, `.`, `_` and `-`, not starting with `.`) and gives each
its own branches: `<project>/swarm/run`, `<project>/swarm/next` and
`<project>/staging`. The checks key on the folder, not on a monorepo flag:
any repository with a top-level `projects/<x>/.file-lengths`,
`.commit-size`, `.crate-tokens` or `.binary-allow` has it read as that
folder's config.

- `projects/<project>/.file-lengths`, `.commit-size`, `.crate-tokens` and
  `.binary-allow` add lines with paths, globs and units relative to that folder (`.` is the
  folder itself). They cannot reach outside it. `limit` lines stay in the
  root `.file-lengths`. A path with rows in two files is an error.
- Each file may only shrink against the same file at the base, so moving
  a row to another file counts as a new row there.
- `<project>/staging` (one folder segment) is a staging branch for the
  commit count and the org hooks check, and for the promotion rule when
  the base has `projects/<project>/`.
- Precondition before a ruleset pins this version: `refs/heads/*/staging`
  carries the same ruleset as `staging` (pull requests required), and
  creating a `*/staging` branch is restricted. Otherwise anyone could
  push commits straight to `<project>/staging` and have the promotion skip
  them.

## Changing a check

The required workflow embeds `scripts/check-file-lengths.sh`, so the job
fetches nothing and the ruleset's pinned commit pins the engine as well.
After editing the script, paste it back into the workflow between
`<<'ENGINE'` and `ENGINE`, indented ten spaces;
`scripts/check-file-lengths.test.sh` fails while the two differ.
`crate-tokens.yml` embeds `scripts/check-crate-tokens.py` in the same way,
checked by `scripts/check-crate-tokens.test.sh` (it fetches only uv and the
pinned tiktoken), and `commit-size.yml` embeds `scripts/check-commit-size.sh`,
checked by `scripts/check-commit-size.test.sh`. `no-binaries.yml` embeds
`scripts/check-binaries.sh`, `scripts/lists/no-binaries.txt` and `scripts/fresh-clone.sh` the same way, and `no-stubs.yml` embeds `scripts/check-no-stubs.sh`, checked by a step in `tests.yml`. The tests run in `.github/workflows/tests.yml` on every
push and pull request.

### How the checks fetch the pull request

The self-hosted runners are shared and keep each repository's workspace
between jobs, so another job can leave it as a blob-less (filtered) or
shallow clone. `actions/checkout` reuses such a `.git`, and a check that
later needs a missing blob fails because the job can no longer fetch it.
So `commit-size.yml`, `file-lengths.yml`, `crate-tokens.yml`,
`path-collisions.yml`, `no-binaries.yml`, `no-stubs.yml`, `agent-guidance.yml` and
`org-hooks.yml` never use
the workspace: `scripts/fresh-clone.sh`, embedded between `<<'CLONE'` and
`CLONE` like the engines, fetches the pull request into a new repository
under `$RUNNER_TEMP`, never with a filter, using the job token through an
environment-only header that is never written to `.git/config`. The commit
size and no-binaries checks fetch the full history of the merge commit and
head (fork heads come through the base repository); the file length and
crate token checks initially fetch only the merge commit and its parents,
two commits deep (crate tokens fetches complete history only for candidate
allowance additions), the path collision and no-stubs checks only the merge commit, and the org hooks
check only the pull request head, one commit deep. `scripts/fresh-clone.test.sh`
replays the blob-less workspace failure and fails while a workflow's copy
differs from the script.

Those four checks compare with the merge commit's first parent, the base
branch tip GitHub built the merge on (`scripts/current-base.sh`, embedded
between `<<'BASE'` and `BASE`), never the event's `pull_request.base.sha`.
A reopened pull request keeps the base.sha from when it was opened while
its merge is rebuilt on the current tip, so comparing with base.sha blamed
it for allow-list rows the base branch gained since. The script fails
unless the merge has two parents and the first was fetched.
`scripts/current-base.test.sh` replays that stale base.sha, since GitHub's
events cannot be replayed end to end, and fails while a workflow's copy
differs from the script.

A change merged here takes effect organisation-wide only when the ruleset's
pinned ref is updated to the new commit. Until then every repository keeps
running the previously pinned version.

### Stale ruleset pins

`scripts/lists/ruleset-pins.txt` is the shared list of required workflows
and commits (`<workflow path> <sha>`). Keep every org ruleset referencing
these workflows in step, including 24585672 (`org-checks-required`), the
other repositories' staging ruleset and mb's evaluate-only shadow copy
when present. When you bump a pin, update every copy and the list together.
The two-column format stays unchanged for git-only consumers.

`.github/workflows/stale-pins.yml` runs `scripts/check-ruleset-pins.sh`
daily on master (GitHub-hosted, and on demand). It discovers org branch
rulesets, fetches each definition and checks every one referencing this
repository's workflows, irrespective of name or enforcement mode. It
always checks 24585672 too. A new staging ruleset needs no hard-coded ID.
Each ruleset must independently match the shared list: matching one cannot
hide drift in another. The check also fails while a pinned workflow file
differs from master's copy or a pin is not an ancestor of master, naming
the commit to bump to, and GitHub emails the failure.

Reading live rulesets needs "Organization administration: read", which
the job token lacks, so live verification requires the repository secret
`RULESET_READ_TOKEN` (a fine-grained token or GitHub App token with that
permission on malcomsonbrothers). Without it, the run warns that the list
is unverified; discovery or fetch errors with a token fail the job rather
than silently skipping a ruleset. This secret is for this repository's own
scheduled job only; no required check ever uses it. Locally, repeat the
option for every saved `GET /orgs/malcomsonbrothers/rulesets/{id}` response:

```sh
scripts/check-ruleset-pins.sh --ruleset required.json --ruleset staging.json
```

After the MAL-966 cutover, mb's bare `staging` is guarded by the staging
lander, not required Actions workflows. The lander reads this same pin
list with git and runs the pinned engines locally. Other repositories'
`staging` branches and mb's production branch keep their required Actions
checks. Before cutover, mb uses bridge PRs with the required Actions
workflows still enforced; the prepared change does not alter any ruleset.
