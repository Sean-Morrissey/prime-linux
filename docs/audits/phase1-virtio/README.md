# Phase 1 · VirtIO display recovery

Local code `8c59496` on `foundation/phase-1`, following the [rollback and hardware retest](../phase1-recovery/README.md) at `783954a`. December 17–18 in Detroit, December 18 UTC, 2026. **Phase 1 remains on hold.** All new sleep tests were confined to disposable guests.

## What changed

`layer/bin/prime-wake` now checks for a recent VirtIO driver error even if Hyprland reports the screen is powered. On the verified 2D profile it requests a larger advertised mode under the existing lock, then restores and verifies the original resolution and refresh rate. It retries restoration up to three times, including when the temporary request timed out. The helper never enters a password, dismisses a lock, restarts the compositor or writes a persistent display configuration.

This is a workaround for one measured configuration. It requires a readable kernel journal, a running hyprlock for this user, a single QEMU Virtual-1 display at 1280×800, normal scale and orientation at the origin, and an advertised 1440×900 mode. Other displays retain the existing power-on path. A detected error on VirGL is reported as a failure without requesting a mode switch. The mode check alone cannot establish that the password prompt is visible.

## Investigation and evidence

QEMU 11.1.4, KVM, q35, UEFI, guest CachyOS kernel 7.3.9-1, Hyprland 0.57.2, 1280×800 at 74.994 Hz. Captures came from the QEMU console. Password input was limited to the VM fixture.

| Experiment | Result |
| --- | --- |
| Existing helper, 2D VirtIO | [Output inactive](post1.png) with DPMS true, compositor and locker alive. [Turning power off and on](dpms2.png) did not recover it. |
| Manual control | Two different temporary resolutions restored a visible lock. Specifying the original refresh rate returned [the initial mode](returned2.png). Omitting it selected 60 Hz. |
| Final helper, 2D VirtIO | [Before](finalstart.png) → [first lock](finalwake1.png) → [first unlock](finalopen1.png) → [second lock](finalwake2.png) → [second unlock](finalopen2.png). |
| Accelerated VirtIO | [Black output](glhook1.png) even after a manual mode change. The [software rendering experiment](softwake.png) also failed with VirGL exposed. The compositor inherited LIBGL_ALWAYS_SOFTWARE=1. This did not establish which renderer actually ran. The temporary setting was cleared. |

The final helper matched SHA-256 `037916b67b4db7d8ce6eb284cfafabbb16c2db91c409a7aea5079c39a483ff9a` in the existing guest. Two QEMU suspend and wake sequences showed kernel deep sleep entry and exit at 04:36:05–06 and 04:36:59–04:37:00 UTC. The boot ID and Hyprland PID 782 stayed unchanged. The two distinct lock processes exited on fixture unlock. The top bar and dock stayed active, Ethernet connectivity was full and the original display mode returned. VirtIO still emitted 0x1203 on resume. The last four seconds sampled after the second unlock contained no further matching errors.

The accelerated experiments ran before the feature guard was added. The final refusal to switch modes on VirGL is covered by a simulated test. Accelerated recovery remains unresolved. No VM graphics defaults were changed.

## Fresh install of the same code

A new overlay on the cached Arch base with CachyOS repositories had no installed Prime tree or display manager. The unattended installer completed from a local Git bundle at `8c59496e823f7cfdf3603f09fd14a88ea1935bce`. The installed updater and recovery helper compared byte-for-byte with the source. The wake helper hash matched. After reboot the firewall, display manager and update timer were active.

The [first login](newgreeter.png) defaulted to Hyprland (uwsm-managed). I used the [session menu](selectprime.png) to [select Prime](chosen.png). ReGreet recorded that selection. The new account used the shipped idle configuration automatically. No user configuration was copied in.

| Clean VM | Result |
| --- | --- |
| 05:01:27–28 UTC | [First login](installed.png) → [wake](cleanwake.png) → [unlock](cleanopen.png). A header update warning appeared on the locked display during the first-login build. The plugin build recovered automatically and [the title bar appeared](settled.png). |
| 05:04:16–17 UTC | [Second wake](cleanwake2.png) → [second unlock](cleanopen2.png). The hyprbars plugin was loaded. The Prime session, panel, dock and update timer were active. |

Both cycles kept the same boot and Hyprland process 1193, restored 1280×800 at 74.994 Hz and returned full virtual Ethernet connectivity. Both emitted 0x1203. All four final 2D cycles across both VMs returned a visible password prompt and unlocked normally. This count excludes exploratory runs, the earlier VGA results and failed VirGL attempts. Both guests were powered off.

## Verification and limits

430 checks passed in 15 suites, plus syntax checks on 252 files. The [previous suite table](../phase1-recovery/README.md) applies with wake checks increased from 6 to 17. The eleven new scenarios cover physical output, multiple screens, scaling, unavailable modes, quiet or inaccessible logs, unlocked sessions, VirGL, delayed errors, interrupted requests and exhausted restore attempts. The GUI suite passed with a Mesa DRI3 warning.

The new install used the local candidate on a cached base. The preceding upgrade and rollback exercises remain separate. No new signed upgrade, overnight timer cycle, physical sleep, Wi-Fi reconnect or full Settings, search and dock click-through was performed. No host deployment or publication. Before release, resolve accelerated display loss, review the first-login session choice and warning, and complete the outstanding [Phase 1 gates](../phase1-recovery/README.md). The local rollback for this change is to restore the wake helper and its test from `783954a` in a separate candidate, which also restores the prior 2D wake limitation.

## Exact paths since 783954a

The workstation log is separate at `/home/sean/Prime-Workspace.md`. Ignored guest fixtures remain in `tests/vm/.work/retest` and `tests/vm/.work/wake-clean`. [Checksums](SHA256SUMS) cover all 19 captures.

```text
layer/bin/prime-wake
tests/check-wake.sh
docs/audits/phase1-virtio/README.md
docs/audits/phase1-virtio/SHA256SUMS
docs/audits/phase1-virtio/chosen.png
docs/audits/phase1-virtio/cleanopen.png
docs/audits/phase1-virtio/cleanopen2.png
docs/audits/phase1-virtio/cleanwake.png
docs/audits/phase1-virtio/cleanwake2.png
docs/audits/phase1-virtio/dpms2.png
docs/audits/phase1-virtio/finalopen1.png
docs/audits/phase1-virtio/finalopen2.png
docs/audits/phase1-virtio/finalstart.png
docs/audits/phase1-virtio/finalwake1.png
docs/audits/phase1-virtio/finalwake2.png
docs/audits/phase1-virtio/glhook1.png
docs/audits/phase1-virtio/installed.png
docs/audits/phase1-virtio/newgreeter.png
docs/audits/phase1-virtio/post1.png
docs/audits/phase1-virtio/returned2.png
docs/audits/phase1-virtio/selectprime.png
docs/audits/phase1-virtio/settled.png
docs/audits/phase1-virtio/softwake.png
```
