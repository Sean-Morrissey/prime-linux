# Prime Linux Phase 1 · 18 December 2026

**Gate open.** The private candidate passed the VM matrix and the ProBook update, reboot and three sleep cycles. The physical desktop upgraded from v2026.12.1 and awaits its first reboot on rc.2. No push, public release or Phase 2.

## Candidate and change inventory

Sean signed v2026.12.2-rc.2 at `4a5e06390099d9888d6c6625656066a86412b692`. The private Git bundle has SHA-256 `99bf5b144b09ec2cb2cdf3095a1130f2bbe18cf137ea04aa8e600ea1290fffd0`. Verification used existing trust, ancestry checks and Git object validation.

- [All 76 paths since rc.1](from-rc1.txt), including 19 outside documentation.
- [All 191 paths since v2026.12.1](from-desktop.txt), including 46 outside documentation.
- [18 VM screenshots and checksums](SHA256SUMS) accompany this report. Captures show the UI. Version, timing and lock observations below come from separate checks. No personal desktop or laptop screenshots are included.

The candidate fixes empty community update results, avoids forcing a healthy title-bar rebuild, reports compositor lock events, migrates lock hooks and allows native logout when the Prime Lua table is absent. It clarifies recovery holds, schedule validation, search results and input restart guidance.

## Tests on the candidate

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

## Physical desktop · pre-restart

On December 18 the stable-managed desktop verified its installed v2026.12.1, the signed successor, ancestry and private mirror. The preflight verified read-only snapshot 273, the separate code and boot archives and the off-machine checksums. Two temporary database refreshes listed the same 44 package versions. Btrfs recorded zero read, write, flush, corruption or generation errors.

Sean approved Update everything at 16:19 Detroit time. The graphical upgrade started at 16:19:55. The package result was recorded at 16:20:56. Sean confirmed completion, a restart request and no displayed errors. This was a **manual** upgrade. All 44 installed versions matched their targets and all 44 previous versions matched read-only snapshot 274. The database check passed, a signed rc.2 was active, service files matched, no migrations or repairs were pending and the timer was active. Wired connectivity, title-bar plugin, bar and dock passed pre-restart checks.

Both boot images matched installed kernels and their initramfs module versions. The default and selected entry remained Linux CachyOS 7.3.9-2. No one-shot boot was queued.

**Recovery blocked.** Review returned status 3. The running system has LTS 6.18.68-1 while snapshot 274 contains 6.18.67-1. The engine requires matching kernel sets. Independently, the trial helper does not accept the extra desktop mounts for root's home, service data, caches, logs, temporary files and Windows. Do not force a trial or advertise a verified rollback. A tested mechanism to keep snapshots paired with matching boot files and support the extra mount layout is needed. Removing Windows alone would not resolve it.

The signed migration respected a custom idle configuration. With explicit per-file approval, Codex saved the original and merged the signed lock, wake and idle hooks into the active desktop configuration, preserving all three original listener blocks byte-for-byte. An isolated headless Wayland test registered 300, 1740, 1800 and 1860 seconds. The test used a separate bus without logind. Real lock, sleep inhibition and wake remain to be verified after login.

## Remaining gate

Verify desktop reboot, session, network and graphics, password lock and wake, unattended update, safe rollback and forward recovery. Complete the physical control audit and collect approved screenshots. The installed timer and a manual success do not prove unattended execution. The earlier ProBook input crash remains unresolved. No guarantee of future hardware safety follows from this matrix.
