---
name: finalize-release
description: Manage sleepdata.org release versions. Starts a new version (X.Y.Z.pre bump with an empty CHANGELOG.md section), moves it through beta/rc builds, and finalizes it by adding any missing changelog entries, setting the final version, dating the changelog header, and creating the annotated vX.Y.Z tag. Use when the user asks to start, bump, finalize, cut, or tag a release/version.
---

# Release versions

Starting a version is one commit; finalizing is two commits plus an annotated tag, matching how 60.0.0, 61.0.0 and 62.0.0 were done.
Args: the target version (for example `63.0.0`). If none is given, ask, or infer the next major from the top `CHANGELOG.md` heading and confirm.

`config/initializers/version.rb` holds `MAJOR`, `MINOR`, `TINY` and `BUILD`, where `BUILD` is one of `"pre"`, `"beta1"`, `"beta2"`, `"rc"`, `"rc2"`, or `nil` for a final release.

## Start a new version (pre)

Do this when work for the next release begins, before the feature commits.

1. In `config/initializers/version.rb` set `MAJOR`/`MINOR`/`TINY` to the new version and `BUILD = "pre"`.
2. Add an empty `## X.Y.Z` section (heading plus blank line) at the top of `CHANGELOG.md`. Feature commits then add their own entries under it, in the format described below, so the changelog is mostly written by release time.
3. Commit only those two files: `Version bump to X.Y.Z.pre`.

## Move to a beta / rc build

Change only `BUILD` (for example `"pre"` to `"beta1"`) and commit it alone as `Version bump to X.Y.Z.beta1`. Do not tag unless the user asks (earlier betas such as `v61.0.0.beta1` were tagged).

## Finalize the release

### 0. Preflight

- `git status --short`: note unrelated uncommitted changes (for example a local `.ruby-version` bump). Never stage them; add only the files named below.
- `git fetch origin` and confirm you are on `main` and not behind `origin/main`.
- Find the previous release: `git tag --sort=-creatordate | head` (ignore `beta`/`rc` tags unless the user wants them), then `git log <prev-tag>..HEAD --format="%h %ad %s" --date=short`.

### 1. Commit one: missing changelog entries

1. Read the top of `CHANGELOG.md`. A not-yet-final section is a bare `## X.Y.Z` heading (no date), possibly already filled in by feature commits; only add what is missing or wrong.
2. Compare it with the commits since the previous tag. Read the diffs of anything unclear, so each entry describes user-visible behavior, not commit wording. Skip tests-only commits, merge noise, and version/changelog commits (a commit that only adds tests for an already-listed change needs no new entry).
3. Add or correct entries in the existing style:
   - `## X.Y.Z` then `### Enhancements`, with bold groups such as `- **General Changes**`, `- **Dataset Changes**`, `- **Dataset Request Changes**`, `- **Review Changes**`, `- **Forum Changes**`, `- **Blog Changes**`, `- **Performance Changes**`, each with `  - ` bullets wrapped near 80 columns.
   - Bug fixes go under `### Bug Fix` (or `## Bug Fix` if matching the surrounding section).
   - Mention measurable results only if they were actually measured (for example query counts).
   - Keep the heading undated in this commit.
4. Commit only `CHANGELOG.md`: `Add X.Y.Z changelog entries` (add the commit trailer required by the session's attribution rules).

### 2. Commit two: finalize version and tag

1. In `CHANGELOG.md` change `## X.Y.Z` to `## X.Y.Z (Month D, YYYY)` using today's date (`date +"%B %-d, %Y"`).
2. In `config/initializers/version.rb` set `MAJOR`, `MINOR`, `TINY` to the target version and `BUILD = nil` (final release; betas use values such as `"beta1"`).
3. Verify: `RAILS_ENV=test bin/rails runner 'puts SleepData::VERSION::STRING'` prints `X.Y.Z`. If code changed since the last full run, run `bin/rails t` and report the result; do not tag on failures.
4. Stage only `CHANGELOG.md` and `config/initializers/version.rb`. Commit: `Version X.Y.Z finalized` (with the commit trailer).
5. Tag the new commit, annotated, with the tag name as the message: `git tag -a vX.Y.Z -m "vX.Y.Z"`.

### 3. Publish (only with confirmation)

Pushing to `origin` is outward-facing. Show the two commits and the tag, then ask before running:

```
git push origin main
git push origin vX.Y.Z
```

Report any unrelated uncommitted files you left alone. Deploying is done separately by the user on the servers.
