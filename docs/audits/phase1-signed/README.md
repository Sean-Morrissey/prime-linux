# Phase 1 | Private signed upgrade and recovery

18 December 2026 · **Signed VM upgrades and the supervised ProBook recovery sequence passed. Phase 1 remains open.**

[ProBook hardware report and timings](probook.md) · [Final VM desktop](0-forward.png) · [VM lock prompt](1-locked.png)

Sean signed `v2026.12.2-rc.1` at `8d9bfb60e26c1bde2a295e8605d386908847f549`. The signed tag object was `b49f9e8a9bbcce5025000eeb8289190f13ca7c5f`. The SHA-256 of the private transfer bundle was `12094cee32299b0e9ddeaee1f302916f558c731da46ac58ed764d52602271761`. Neither the bundle nor a release was published.

[128 paths since v2026.12.0](../phase1-private/changes-from-probook.txt) · [126 paths since v2026.12.1](changes-from-desktop.txt) · [19 VM screenshot checksums](SHA256SUMS) · [Prior 458 checks, 256 syntax checks and 9 QA wakes](../phase1-private/README.md) · [Hardware procedure](../phase1-private/hardware.md)

## Rehearsal

Both disposable UEFI KVM guests used a cached minimal Arch base with CachyOS repositories, kernel 7.3.9-1, virtual Ethernet, split VirtIO graphics and passwordless administrative access. The operator selected Prime in SDDM. Each started with a verified earlier release and used its installed public trust. A per-process Git URL substitution supplied a private bare mirror to the installed graphical updater. The configured remote was left in place. No test key was added.

| Signed starting point | Graphical update | Restart | Locked wake and return |
| --- | --- | --- | --- |
| [v2026.12.0 stable](0-baseline.png) | [Panel](0-upgrade.png) · [Result](0-result.png) | [Login](0-upgradedlogin.png) · [Desktop](0-afterboot.png) | [Lock](0-locked.png) · [Unlocked](0-opened.png) |
| [v2026.12.1 stable-managed](1-baseline.png) | [Panel](1-upgrade.png) · [Result](1-result.png) | [Login](1-upgradedlogin.png) · [Desktop](1-afterboot.png) | [Lock](1-locked.png) · [Unlocked](1-opened.png) |

* **4/4 refusals.** Each installed updater refused an unsigned candidate and a changed tag before installation. The installed revision stayed unchanged. Fetching did advance the remote tracking ref.
* **2/2 signed upgrades.** Both guests took a separate baseline snapshot #3 and completed Update everything. After reboot both verified the exact release, matching recovery helper and display generator, active timer, session, bar, dock and title bars. No pending migrations, configuration errors or repair flags were observed.
* **2/2 deep sleep cycles.** Both used the automatic software-rendered 2D console from login. The lock prompt was visible at the roughly six-second observation and each session survived unlock. The VirtIO driver still logged error 0x1203. Shorter display gaps and single-device accelerated resume remain unverified.

## Recovery

The v2026.12.0 guest alone received an older signed libzip package as a test fixture. The update moved 1.11.4-2 to 1.12.1-1 and created snapshot #6. The other guest had no pending package changes and supplied no new rollback target.

1. The installed recovery engine verified #6 and staged a one-boot trial. [Trial login](0-triallogin.png) and [trial desktop](0-trial.png) were captured. The older package returned, updates paused, the home marker survived, and Ethernet and title bars worked.
2. Keeping the trial survived [another reboot](0-kept.png). Reapplying the package update produced snapshot #2 in the restored history.
3. [Final login](0-forwardlogin.png) and [desktop](0-forward.png) followed the last restart. The new package and signed candidate were present. The timer was active, updates resumed, snapshot #2 passed trial review and no repair was pending.

The VM used a manual update through the panel and engine-level recovery. On the ProBook the owner used graphical recovery controls, completed three deep sleep cycles and verified the desktop after each reboot. Automatic Wi-Fi returned after every wake and reboot. Snapshot #52 rolled the system packages back, Keep persisted, then all 15 newer package versions survived the final restart. No physical screenshots were collected.

## Local follow-up after the hardware run

Unsigned local commit `b1e6f2d28658ad8a07e030a7a2d3379524436565` is isolated from the installed candidate. The ProBook confirmed that the installed and native package lists were identical. The new helper accepts a silent paru exit of 1 only after successful independent checks establish a nonempty native-only installation. Errors, partial output, timeouts and unaccounted packages still surface. The updater now invokes the existing title-bar readiness check, which rebuilds a missing or incompatible plugin. The speedup remains unmeasured on hardware.

| Change | Files |
| --- | --- |
| Community status and title-bar check | `layer/bin/prime-update`, `layer/bin/prime-updates-count` |
| Shared query and service integration | `layer/system/updates/prime-aur-query`, `layer/system/updates/prime-system-update`, `layer/system/install-system.sh` |
| Test fixtures and regressions | `backends/arch/test-system-update.sh`, `tests/check-update-aur-panel.sh`, `tests/check-waybar-updates.sh` |

All **470 checks across 16 Phase 1 suites** passed in isolation, plus **257 syntax checks**. Compared with the [previous suite table](../phase1-private/README.md), the engine increased from 238 to 241 and the counter and panel suite from 17 to 26. The other 14 counts were unchanged. The signed hardware run used the earlier candidate.

## Remaining gate

1. Investigate the earlier touchpad crash, Safe Mode logout failure and lock status discrepancy. Verify the repaired behavior under supervision. All three observed wakes required a password.
2. Qualify a privately signed follow-up using existing trust. Repeat the panel checks for empty and populated community lists, cancellation and failure, time a healthy title-bar check and confirm a stale plugin is rebuilt. Repeat signed VM and hardware regression checks on the final revision.
3. Verify unattended upgrade and reboot on Sean’s desktop and a fresh install from stock media. Verify recovery, graphics, connectivity and login on the supported layouts. The [earlier timer test](../phase1-gate/README.md) covered an ordinary package update on an older guest.
4. Complete the Phase 1 Settings, search, dock and update controls audit, including scheduling and pause. Attach consented desktop and clean-install screenshots and record exact revisions. Hold Phase 2 and publication until sign-off.
