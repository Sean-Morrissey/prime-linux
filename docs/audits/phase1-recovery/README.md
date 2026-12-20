# Prime Linux Phase 1 · rollback and wake retest

December 17, 2026 in Detroit · December 18 UTC. Local branch `foundation/phase-1`, code `b2471cb`, based on the [first audit](../phase1/README.md) at `769a570`. **Hold Phase 1.** The recovery trial worked on the supported VM layout. Default VirtIO graphics still lost output. The physical test covered the installed release. No signing, publishing or desktop deployment took place.

## One supervised physical suspend

The clean desktop ran `v2026.12.1` at `39394c5`, CachyOS `7.3.9-2-cachyos`, systemd-boot with Secure Boot, a second LTS kernel and Btrfs. The only live test was the authorized suspend and its health checks.

| Observation | Result in Detroit local time |
| --- | --- |
| Deep sleep | Kernel entry 22:27:00, exit 22:27:31. Success and failure counters changed from 0/0 to 1/0. |
| Wake source | The 45-second transient wake timer fired at 22:27:41, ten seconds after resume. The source of wake is unknown. The timer ended and no RTC alarm remained. |
| Display and session | Same Hyprland process before and after, display powered at 1920×1080 and 60 Hz, bar and dock active. Lock enforcement was not independently captured. No personal desktop images collected. |
| GPU | The desktop's graphics card completed a two-second offscreen glmark2 rendering check. AMD logged MODE1 resets. The filtered kernel log showed no error-priority GPU or network driver events. |
| Network | NetworkManager transitioned from limited to global connectivity at 22:27:38, seven seconds after resume. Ethernet was in use. The MT7922 Wi-Fi radio stayed enabled and disconnected. Cached scan results do not establish reconnection. |

## Rollback and forward update

The disposable guest used UEFI systemd-boot, separate Btrfs root and home, a VFAT boot partition, a single CachyOS 7.3.9-1 kernel, virtual Ethernet and Secure Boot off. It started from a cached Arch base with CachyOS repositories and the earlier Prime build `71f2cf7`. Local candidate files were copied into the guest. This exercised package recovery with a modified checkout. Signed release delivery and a fresh installation of the exact final commit remain open.

1. Seeded libzip 1.11.4-2. A noninteractive update created Snapper snapshot 6, installed tree and upgraded libzip to 1.12.1-1.
2. Opened the native Undo flow through `prime-update --undo`. [Review](confirm.png) → [confirm Try once](confirm2.png) → [restart instructions](staged.png). The next guest boot selected a writable sibling of snapshot 6. The old libzip returned, tree was absent, the home sentinel survived and the new snapshot store mounted automatically. A service start during the trial paused updates.
3. [Pending decision](pending2.png) → [confirm Keep](confirmkeep.png) → [success](kept.png). Keep created baseline 1. The real system update timer ran with a temporary five-second schedule, one-second accuracy, no random delay, an all-day window and no idle delay. The service exited successfully, created snapshot 2 and restored libzip 1.12.1-1. A reboot retained the chosen root, full connectivity, the home sentinel and an active timer. The verifier accepted snapshot 2. No manual remount or timestamp reset was needed.
4. After tightening the boot checks, repeated the engine trial using snapshot 7. Adding a disposable boot configuration made Keep exit 3. Removed the test change and rebooted without accepting. The original default returned with tree installed. Cancel succeeded and verification accepted snapshot 7. Repeated the trial and Keep with unchanged startup files. The timer updated again. After reboot the root and store matched, tree was absent, libzip was current, the sentinel survived, networking and the timer were healthy and snapshot 2 verified.

The screenshots cover the graphical trial before the last safeguards. The second trial exercised the guarded engine directly. Final status and update pause changes received local automated coverage only. Settings, search and dock entry points still need a complete click-through on the final build. The accelerated timer did not exercise the ordinary overnight schedule.

### Boundaries

Automatic staging requires a supported Type 1 entry with an explicit default, a matching fstab, separate @home, a read-only Prime snapshot containing the same installed helpers, and matching kernel and tracked boot files. The updater serializes recovery and pauses Prime updates during a trial. Keep checks the generated entry, tracked boot digest, running root, snapshot mount, kernel image, NetworkManager and display manager. Cancel removes the verified trial entry after returning to the default. Both paths retain Btrfs copies. Space reclamation and stale trial state on an older root still need work. Startup files are shared. Kernel changes, power loss, other layouts and the manual fallback remain unproven.

## Display wake

The idle templates wait for locking before sleep. The wake helper retries display power-on and checks the enabled monitors reported by Hyprland. It never unlocks or replaces the session. Existing user configurations were preserved.

| Guest display | Observed outcome |
| --- | --- |
| Standard VGA, 1280×800 | Two deep sleeps, two visible lock screens and two successful fixture unlocks into the same compositor process, with full connectivity. The idle log recorded lock before inhibitor release and the wake helper ran. [Second wake](resumed2.png) · [unlocked](awake2.png) |
| Default VirtIO VGA | Lost display output after deep sleep. A later observation showed a fresh boot at the greeter. Switching to s2idle did not restore usable output. |
| VirtIO VGA with PCI soft reset suppressed | Kernel resumed, compositor and locker remained running and networking returned. The display remained [inactive](pmfinal.png) with repeated DRM 0x1203 errors. |

The VM runner offers standard VGA via `PRIME_VM_VGA=1`. The tests used the equivalent display configuration in the disposable harness. VirtIO remains the default. Changing both the software and the display model prevents attributing success to the helper alone. The guest is powered off.

## Automated verification

419 passing checks across 15 suites. Syntax passed separately for 252 files. The virtual display run emitted a Mesa DRI3 warning and exited successfully. Counts exclude manual VM and hardware observations.

| Suite | Passed |
| --- | ---: |
| backends/arch/test-system-update.sh | 238 |
| tests/check-foundation-ui.sh | 15 |
| tests/check-installer-exit.sh | 7 |
| tests/check-menus.sh | 18 |
| tests/check-no-rewind.sh | 10 |
| tests/check-settings-app.sh | 36 |
| tests/check-static.sh | 40 |
| tests/check-titlebars.sh | 5 |
| tests/check-update-aur-panel.sh | 7 |
| tests/check-update-private.sh | 3 |
| tests/check-update-rewritten.sh | 4 |
| tests/check-waybar-updates.sh | 13 |
| tests/check-first-session.py | 7 |
| tests/check-recovery.py | 10 |
| tests/check-wake.sh | 6 |

## Exact changes since the first audit


```text
backends/arch/test-system-update.sh
layer/bin/prime-idle
layer/bin/prime-panel
layer/bin/prime-settings
layer/bin/prime-snapshots
layer/bin/prime-update
layer/bin/prime-wake
layer/default/hypr/hypridle.conf
layer/system/install-system.sh
layer/system/updates/prime-recovery
layer/system/updates/prime-system-update
tests/check-foundation-ui.sh
tests/check-recovery.py
tests/check-wake.sh
tests/vm/run.sh
docs/audits/phase1-recovery/README.md
docs/audits/phase1-recovery/SHA256SUMS
docs/audits/phase1-recovery/awake2.png
docs/audits/phase1-recovery/confirm.png
docs/audits/phase1-recovery/confirm2.png
docs/audits/phase1-recovery/confirmkeep.png
docs/audits/phase1-recovery/kept.png
docs/audits/phase1-recovery/pending2.png
docs/audits/phase1-recovery/pmfinal.png
docs/audits/phase1-recovery/resumed2.png
docs/audits/phase1-recovery/staged.png
```

[SHA-256 checksums](SHA256SUMS) cover all nine guest captures. The workstation AI log is separate in `~/Prime-Workspace.md`. Ignored VM fixtures and logs are excluded from the repository.

## Next gate

Resolve the VirtIO blank display and repeat visible lock and unlock tests. Verify the normal update schedule, clean installation and upgrade to a signed candidate, then test physical Wi-Fi reconnection, graphics, locking and recovery on that build with Sean's approval. Phase 2 remains on hold.
