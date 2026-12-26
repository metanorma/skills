---
name: metanorma-release
description: Use when cutting a Metanorma or flavour release, checking which flavours still need publishing, or verifying a release batch covered every public and private flavour. Triggers on release batches, RubyGems or GitHub Packages publishing, version bumps, and "did we release X?" questions.
---

# Releasing Metanorma flavours

A Metanorma release batch is complete only when every flavour in the roster
is either released or explicitly skipped. The roster is `flavors.yml`; the
inventory script is the gate. Public flavours publish to RubyGems, private
flavours publish to GitHub Packages — neither channel may be checked from
memory.

## Files

- `flavors.yml` — canonical roster: every public and private flavour, its
  channel, workflow file, version input, and version file. Retired flavours
  are listed separately so the drift check ignores them.
- `scripts/flavor_release_inventory.rb` — reads the roster and GitHub, prints
  per-flavour status, and audits the roster against the organization.

## Procedure

1. **Check the roster first.**

   ```sh
   ruby skills/metanorma-release/scripts/flavor_release_inventory.rb --check
   ```

   Fix every `drift` (a flavour repository with a release workflow that is
   missing from the roster, a renamed workflow, or a channel mismatch) and
   every `gap` (a flavour repository with no release workflow) before
   releasing. A missing private flavour here is exactly how a release batch
   ships without BSI, NIST, EVS, or BSH.

2. **Read the inventory.**

   ```sh
   ruby skills/metanorma-release/scripts/flavor_release_inventory.rb
   ```

   Rows to act on: `needs release (N)`, `release pending`, and
   `last release failed`. `AHEAD` counts non-version-bump commits since the
   latest tag, so a merged fix that was never released shows up even when the
   version number already matches the tag.

3. **Dispatch each channel with its own input.** Roster rows carry the
   workflow file and the input name. Public flavours use
   `release.yml` (`next_version`); private flavours use
   `release_github_packages.yml` (`next_version`) and need the
   `METANORMA_CI_PAT_TOKEN` secret. Pass an explicit patch version, or
   `skip` only when the version on `main` is already the intended release.
   Never invent a minor or major version — the owner decides those.

4. **Verify, do not assume.** A dispatched workflow is not a release. Rerun
   the inventory and confirm every acted-on row reads `up to date` with a
   successful latest run.

5. **Record skips.** Any flavour left unreleased on purpose gets a one-line
   reason in the release PR or issue. No silent omissions.

## Channel reference

| Channel | Visibility | Workflow | Auth | Published at |
|---|---|---|---|---|
| `rubygems` | public | `release.yml` | OIDC trusted publishing | rubygems.org |
| `github-packages` | private | `release_github_packages.yml` | PAT (`METANORMA_CI_PAT_TOKEN`) | GitHub Packages |

## Common mistakes

- **Checking only RubyGems.** The four private flavours never appear there;
  read the roster.
- **Trusting the version number.** A merged fix can sit on `main` with the
  version already matching the tag; the `AHEAD` column is the signal.
- **Calling a pushed workflow a release.** Confirm the run's conclusion and
  rerun the inventory.
- **Hand-editing version files.** Pass the version to the release workflow;
  it bumps, tags, and publishes.
- **Treating archived flavours as active.** Archived rows are informational;
  move them to `retired` in the roster.
