# Prime Linux Phase 1 · 18 December 2026

**Phase 1 remains open.** The physical desktop and ProBook each passed three deep sleeps on rc.2. The desktop now runs signed rc.3. The desktop completed a trial of snapshot 278 and returned to its original updated root. No push, public release or Phase 2.

## rc.2 candidate and change inventory

Sean signed v2026.12.2-rc.2 at `4a5e06390099d9888d6c6625656066a86412b692`. The private Git bundle has SHA-256 `99bf5b144b09ec2cb2cdf3095a1130f2bbe18cf137ea04aa8e600ea1290fffd0`. Verification used existing trust, ancestry checks and Git object validation.

- [All 76 paths since rc.1](from-rc1.txt), including 19 outside documentation.
- [All 191 paths since v2026.12.1](from-desktop.txt), including 46 outside documentation.
- [22 screenshot checksums](SHA256SUMS) accompany this report. Captures show the UI. Version, timing and lock observations below come from separate checks. Only the approved Prime recovery panel was captured on physical hardware.

The candidate fixes empty community update results, avoids forcing a healthy title-bar rebuild, reports compositor lock events, migrates lock hooks and allows native logout when the Prime Lua table is absent. It clarifies recovery holds, schedule validation, search results and input restart guidance.

## Tests on rc.2

573 checks passed in 18 suites, plus 260 syntax checks. The GUI harness used isolated state and Xvfb. DRI3 warnings did not fail the checks.

| Suite | Passed | Suite | Passed |
|---|---:|---|---:|
| Arch system update | 246 | Hypr Lua | 52 |
| Update UI | 34 | Waybar updates | 26 |
| AUR panel | 7 | Title bars | 5 |
| Installer exit | 8 | Private updates | 4 |
| No rewind | 10 | Rewritten history | 4 |
| Wake | 33 | VirGL | 13 |
| Foundation UI | 15 | Menus | 18 |
| Settings app | 36 | Static | 40 |
| First session | 12 | Recovery | 10 |

The [control audit](../phase1-ui-final/README.md) includes five test screenshots. It covers Settings, search, launcher routing and update controls. Some actions used isolated dispatchers. An exhaustive physical click-through remains open.

## Signed upgrades and wake

The clean rc.1 VM and the previous-release v2026.12.1 managed VM each rejected an unsigned and an altered tag. The installed revision stayed put in all four refusals even when remote tracking changed. Both then accepted the signed candidate through the graphical updater using a private mirror. Launch times were 19:58:15 and 19:58:16 UTC. Both recorded success at 19:58:24. Snapshots 3 and 4 were observed across the two systems. No updates remained, no false AUR warning appeared and no forced rebuild was observed.

| VM | Update | Locked | Resume | Unlocked |
|---|---|---|---|---|
| Clean | [Result](clean-upgrade.png) | [Lock](clean-locked.png) | [Wake](clean-wake2.png) | [Desktop](clean-open2.png) |
| Prior | [Result](prior-upgrade.png) | [Lock](prior-locked.png) | [Wake](prior-wake2.png) | [Desktop](prior-open2.png) |

Both rebooted and reached deep sleep. The lock hint was set while locked and cleared after authentication. The password UI was visible by six seconds after resume, with the same compositor and connectivity after unlock. The accepted 2D path keeps the display on virtio-vga from login. The separate VirGL device still reported DRM error 0x1203 on resume. Single-adapter accelerated recovery remains unproven. [Logout](prior-logout.png) reached the greeter after simulating an absent Lua table. This did not reproduce a real input crash.

## Fresh installation, unattended update and recovery

Installed the signed candidate with `bash install.sh --yes` on a cached minimal Arch VM with CachyOS repositories and no existing desktop or display manager. A stock ISO installation remains unverified. See [greeter](fresh-beforelogin.png), [desktop](fresh-signeddesktop.png) and [locked session](fresh-locked.png).

The ordinary timer ran 20:29:56–20:30:04 UTC in the configured 19–23 window without clock changes. Snapshot 5 preceded the nightly upgrade of fastfetch 2.72.0-1 to 2.73.0-1 and libzip 1.11.4-2 to 1.12.1-1. A signed older libzip provided the fixture. No repair remained. The [idle display](fresh-timer.png) had blanked by the timer run. The [notification after reboot](fresh-nightly.png) and package state confirmed completion.

The VM guard refused changes until explicit test opt-in. [Trial](fresh-trial.png) restored the older pair, paused updates and preserved the home sentinel. [Keep](fresh-kept.png) survived reboot and scheduling resumed. Reapplying both updates and rebooting reached the [login screen](fresh-forwardlogin.png) and [desktop](fresh-forward.png). Snapshot 2 in the new history held the older versions and qualified for trial. Package database, signature, timer, desktop, configuration, title bars and connectivity checks passed.

## ProBook 450 G3

After [rc.1 rollback and forward verification](../phase1-signed/probook.md), the laptop had a new snapshot history. A verified Prime code backup and read-only snapshot 6 preceded the graphical rc.2 upgrade. Only fastfetch was pending. The package result arrived 22 seconds after launch, at 15:20:11 Detroit time. The title-bar build log did not change. Sean confirmed an empty community result and completion without a restart request. The earlier 109-second run involved 15 packages and measured the entire panel, so these timings cannot establish a speedup.

Snapshot 7 qualified for trial with fastfetch 2.72.0-1.1, compared with installed 2.73.0-1.1. The engine matched, the package database was clean and no migrations remained. After the supervised 15:24 reboot, Wi-Fi reached full connectivity in 13.5 seconds. No active Ethernet, configuration errors or Safe Mode. Title bars, bar and dock worked.

| Deep sleep, local time | Full Wi-Fi | Authentication |
|---|---|---|
| 15:26:10–15:26:22 | 15:26:26 | Lock process and hint observed, cleared after password |
| 15:27:49–15:28:02 | 15:28:06 | Sean confirmed password, sampled after unlock |
| 15:30:07–15:30:29 | 15:30:33 | Sean confirmed password, sampled after unlock |

Three kernel successes and zero failures. An extra prompt without a counter increase was excluded. The same session returned with working network access. The earlier touchpad assertion remains unresolved. No tap settings changed. Physical rollback and forward recovery were exercised on rc.1, and the fresh VM exercised them on rc.2.

## Physical desktop · rc.2

On December 18 the stable-managed desktop verified its installed v2026.12.1, the signed successor, ancestry and private mirror. The preflight verified read-only snapshot 273, the separate code and boot archives and the off-machine checksums. Two temporary database refreshes listed the same 44 package versions. Btrfs recorded zero read, write, flush, corruption or generation errors.

Sean approved Update everything at 16:19 Detroit time. The graphical upgrade started at 16:19:55. The package result was recorded at 16:20:56. Sean confirmed completion, a restart request and no displayed errors. This was a **manual** upgrade. All 44 installed versions matched their targets and all 44 previous versions matched read-only snapshot 274. The database check passed, a signed rc.2 was active, service files matched, no migrations or repairs were pending and the timer was active. Wired connectivity, title-bar plugin, bar and dock passed pre-restart checks.

Both boot images matched installed kernels and their initramfs module versions. The default and selected entry remained Linux CachyOS 7.3.9-2. No one-shot boot was queued.

**Recovery blocked.** Review returned status 3. The running system has LTS 6.18.68-1 while snapshot 274 contains 6.18.67-1. The engine requires matching kernel sets. Independently, the rc.2 trial helper does not accept the extra desktop mounts for root's home, service data, caches, logs, temporary files and Windows. Do not force a trial or advertise a verified rollback. The changed kernel still prevents trial on rc.3. Removing Windows alone would not resolve it.

The signed migration respected a custom idle configuration. With explicit per-file approval, Codex saved the original and merged the signed lock, wake and idle hooks into the active desktop configuration, preserving all three original listener blocks byte-for-byte. An isolated headless Wayland test registered 300, 1740, 1800 and 1860 seconds. The test used a separate bus without logind. After login the signed hooks were active with a logind sleep inhibitor.

The 16:31 reboot loaded the expected 7.3.9-2 kernel. Verified the signed checkout, 44 installed targets, database, graphics, title bars, top bar, dock, timer and full Ethernet access in 15.4 seconds. Desktop Wi-Fi was disconnected. An existing grub-btrfsd service failure and AMD Overdrive advisory remain separate observations. Sean locked from the power menu and authenticated back into the same session. The lock hint and single locker process appeared and cleared.

| Deep sleep, Detroit time | Full Ethernet | Delay from wake |
|---|---|---|
| 16:38:43–16:38:57 | 16:39:05 | 8 s |
| 16:39:33–16:39:56 | 16:40:03 | 7 s |
| 16:40:25–16:40:59 | 16:41:06 | 7 s |

Three kernel successes, zero failures. Sean confirmed password entry each time. The same compositor survived, with the lock hint and locker clearing after authentication. The temporary observer was stopped. Recovery review on 274 returned status 3 and Sean saw the generic refusal.

## rc.3 recovery follow-up

Sean signed v2026.12.2-rc.3 at `e2bdf8b3593cf4e50c06d1a2802a9a4be343e7ef`. Private bundle SHA-256 `224bb22138bc4b92e1ede6bddb90f15a8067f40f8f25be4027987db0f5f512ee`. The existing release key verified the exact tag. Object and ancestry checks passed. [All paths since rc.2](from-rc2.txt) include the earlier report and six implementation or test files. [All 213 paths from v2026.12.1 to signed rc.3](rc3-from-desktop.txt) include 46 paths outside documentation.

- `layer/system/updates/prime-recovery` checks the extra CachyOS Btrfs mounts, temporary filesystem and specific NTFS declaration against the live layout. Trial and Keep validate shared mounts. Package state remains on root.
- `layer/system/updates/prime-system-update` and `layer/bin/prime-snapshots` explain confirmed kernel differences and withhold restore actions. The [kernel warning](kernel-mismatch.png) uses synthetic snapshot 42. The physical refusal on 274 was on rc.2.
- `backends/arch/test-system-update.sh`, `tests/check-recovery.py` and `tests/check-update-ui.sh` add regression coverage. **588 checks passed in 18 suites, plus 260 syntax checks.** The rc.2 table applies with Arch at 256, recovery at 14 and Update UI at 35.

### Isolated verification

A disposable KVM overlay used the candidate helper bytes before signing, a single kernel, five extra Btrfs subvolumes, tmpfs and a synthetic NVMe NTFS volume. A manual libzip upgrade from 1.11.4-2 to 1.12.1-1 made snapshot 7. Trial boot restored the older version and blocked updates. Disconnecting the test NTFS mount made Keep refuse with status 3 and preserved the trial marker. Remounting allowed Keep. Reboot verified the kept default and new snapshot store. Reapplying the upgrade made snapshot 2. Another reboot confirmed the newer version, working services, database and network, preserved sentinels and an eligible snapshot 2. This fixture tested neither the physical Windows partition nor dual-kernel recovery.

A separate disposable rc.2 VM installed the signed candidate through [Update everything](rc3-update.png). After [reboot to the greeter](rc3-greeter.png), verified the clean signed commit, installed helper bytes, libzip 1.12.1-1, eligible snapshot 7 containing 1.11.4-2, healthy database, active timer, display manager and network. This signed run stopped after recovery review.

### Physical desktop

Verified read-only baseline 277, a separate rc.2 bundle with a complete history, its signature, and an archive compared against the live boot files. These backups are on the desktop drive. Only earlier backups were copied off machine. The private mirror applied to the updater process alone. Launch at 17:12:11 and package receipt at 17:12:31 were 20 seconds apart. Sean reported completion without a warning or restart request. The signed checkout and both installed helpers matched. The active timer, network, title bars, boot archive comparison and database checks passed.

| Package | Snapshot 278 | Installed |
|---|---|---|
| discord | 1:1.0.175-1 | 1:1.0.176-1 |
| nvtop | 3.4.0-1.1 | 4.0.0-1.1 |
| python-filelock | 4.2.9-1 | 4.2.10-1 |

Sean followed the dock, Settings search and Undo route to review 278 (screenshot withdrawn: it was a capture of the real desktop), then confirmed Try once. Verified a separate trial root and snapshot store, matching recovery receipt, update hold, matching images and one-shot EFI selection. The initial effective default reflected the one-time override. The persistent loader default is linux-cachyos.conf with no persistent EFI override.

At 17:17:38 Detroit time a new boot selected the separate trial root and its own snapshot store. Secure Boot remained enabled. All three packages matched the older column, the database passed, and the shared home still ran signed rc.3. The recovery hold blocked automatic updates. Verified full connectivity, a live 1920 × 1080 display, title bars, dock and top bar, with no nonempty Hyprland configuration errors. Sean confirmed normal files, desktop and the Keep option. The original startup files still matched the archive. The one-time selection was consumed, the original system was again the default, and Btrfs reported zero device errors.

At 17:22:47 a different boot returned to the original root. The selected and default entry both read linux-cachyos.conf. All three newer versions were installed again. The signed rc.3 checkout was clean, the two helpers matched and Secure Boot remained enabled. The database check, full network access, title bars, dock and bar passed. Sean confirmed Finish recovery. The trial marker and temporary boot entry disappeared. No one-shot selection or repair remained. The two trial subvolumes remain on disk by design. The boot archive comparison differed only at loader/random-seed after reboot. Both kernels, initramfs images and original loader entries matched. Backup checksums passed and snapshot 278 qualified again.

### Unattended evidence

The timer is enabled and active under automatic policy, with no pause, no recovery hold and zero failures. The last manual run at 17:12:31 on December 18 prevents a due check for 20 hours. The first normal eligible window is December 20 from 03:00 to 06:00 Detroit time, subject to power, idle and package availability. No additional watcher, clock adjustment or policy change was made.

The December 16 desktop history reports a successful nightly run with snapshot 242. Package records show a completed transaction that minute. This predates these candidates. Between rc.2 and rc.3 the timer, service, default update configuration and scheduling code from cycle_gates through cmd_cycle are byte-identical. The clean VM exercised rc.2 scheduling. Live rc.3 unattended installation still needs its own observation.

## Follow-up before a public release

- Verify an actual unattended package upgrade on the physical candidate, including the next boot. Exercise installation from stock media and finish the physical control audit. The screenshot sets cover 22 candidate images and five isolated control captures.
- Keep changed-kernel snapshots such as 274 blocked until matching boot images can be recovered. Avoid permanent Keep on this dual-kernel desktop until the alternate LTS entry follows the kept root. Trial and return proved the original system comes back. The ProBook and disposable VMs separately demonstrated permanent rollback and forward package reapplication.
- Investigate the earlier ProBook touchpad crash. Retain the accepted 2D guest path. A single accelerated adapter remains unverified after wake.

[December 19 follow-up](../phase1-followup/README.md) covers the stock installation, signed rc.3 unattended VM run, touchpad diagnostics and unsigned recovery and authorization changes.
