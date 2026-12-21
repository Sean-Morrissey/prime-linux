# Recovery coverage: the v2026.10.0 scenarios (rc.6)

`tests/check-desktop-upgrade.sh` rehearses the published updater and signed
recovery in a throwaway account. `tests/recovery-in-container.sh` runs it in a
disposable Arch container. Three of its scenarios need an account that starts on
v2026.10.0, the release whose accounts receive the desktop-upgrade migration.

| Scenario | What it proves | Needs |
|---|---|---|
| Layout, Hyprland 0.57 and window-rule migrations | The update sets `window_layout` to `tidy`, keeps `dock_position`, writes `hyprland.lua` and drops the old float rule | An account on v2026.10.0, so the migrations are pending |
| Pre-migration backup and single recovery point | One `*_before-desktop-upgrade.tar.gz` holds the original settings and dock pins, and a repeated update adds no second copy | The same |
| Restoring the pre-migration settings copy | Settings restores that copy via the menu path, migrates again and undoes. Permissions and keys are not reverted. A damaged backup is refused and current settings stay untouched | The backup made by the scenario above |

## Why they skip by default

The D57 history rewrite removed v2026.10.0 from this repository. The repository
has no `v2026.10.0` tag, and its oldest release tag is `v2026.12.0`. The public
repository's tags are v2026.12.0, v2026.12.1 and v2026.12.2, checked read-only
with `git ls-remote`. The public archive repository publishes no tags. The
container bundles only this repository, so in a default run, the gate included,
the three scenarios print `SKIP` with this reason.

## The authentic baseline, where it exists

Local clones of the history from before the rewrite still have the annotated
`v2026.10.0` tag. It is at commit `7def775cf52fc112060806e9b59e1eaae6bdfd6c`,
signed by release key `9E04CC6DCD67F5DC95FECB8654BBD88772267D63`. This
checkout's `layer/system/release/release-keys.asc` ships that same key. The tag
can therefore be verified against the current trust root, and nothing needs
reconstructing. No baseline was fabricated or re-signed.

Run the scenarios against it with:

    PRIME_LEGACY_BASE_REPO=<clone with the v2026.10.0 tag> tests/recovery-in-container.sh

The runner bundles only `refs/tags/v2026.10.0` and its history, then fetches it
into the container's copy. It rehearses v2026.12.2 first, then v2026.10.0.
Inside the container, `prime-release-verify` checks the tag against this
checkout's release key before the account is created from it. A tag that fails
verification stops the run.

v2026.10.0 shares no history with the rewritten branch. The rehearsal therefore
moves the throwaway origin's `stable` branch to the candidate rather than
fast-forwarding it. This is what the published history did. The v2026.10.0
updater installed in the account must then take its "history was started
afresh" path, which it allows only for a target signed by a trusted key.

Result on 2026-12-21, in the arch container from this branch: v2026.12.2
baseline 3 PASS, 3 SKIP. v2026.10.0 baseline 7 PASS, 0 SKIP.

## What is covered without it

- **v2026.12.2 → current:** the published updater keeps the layout and
  customizations. A signed bad change followed by a signed fix restores the
  tested tree and preferences. An unsigned follow-up is refused before setup.
  This runs in every default and gate run.
- **Any later signed release → current:** set `PRIME_UPGRADE_BASE`, for example
  `v2026.12.1`.
- **rc.4 → rc.5:** the signed upgrade was rehearsed with the installed updater
  in a VM and on the laptop. See the rc.5 release handoff.
- **Rewritten history:** `tests/check-update-rewritten.sh` checks that an
  untouched copy follows a restarted history and an edited copy is left alone.

## Owner decision

The gate cannot run the three scenarios on its own until the repository has a
verifiable v2026.10.0 baseline. Two ways to provide one:
- The release owner fetches the signed tag into the release repository. This
  adds a tag, so it is a governor or owner action.
- The release owner sets `PRIME_LEGACY_BASE_REPO` for the gate run.
