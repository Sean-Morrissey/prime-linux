# Prime Linux Phase 1 gate report

December 19, 2026 UTC · December 18 in Detroit

**Phase 1 is closed for private development.** Sean moved the overnight observation out of the gate. Development can proceed to Settings. The evidence covers multiple private builds. Neither physical computer has the newest build. Public distribution still requires separate approval.

## What passed

- **Installed machines.** The desktop and ProBook each passed a signed upgrade, restart, authenticated unlock, three deep sleeps, network reconnection and checks of the title bars, top bar and dock. The desktop tried snapshot 278 once and returned to the newer packages. The ProBook kept snapshot 52 and installed the newer packages again. [Hardware results and build versions](../phase1-rc2/README.md) and [desktop review screenshot](../phase1-rc2/rc3-desktop-review.png).
- **Controls.** The physical checks covered dock and search navigation, installing, pending updates, snapshots and the supported recovery choices. The installed ProBook Settings window exercised ten policy, hour and pause changes on Wayland. All ten matched the backend using the existing admin connection for privileged actions. The original configuration matched byte for byte afterward, with Automatic, 03:00–06:00, no pause and an active timer. Reported manual Pause initially disagreed with the backend. One native authorization run confirmed Pause and restoration. A repeat timed out waiting for the prompt to complete. No pause remained. Full repeated physical password authorization is unproven.
- **Fresh system.** [Stock install and controlled nightly upgrade](../phase1-followup/README.md). In the stock installation VM, signed rc.4 updated CMake, made snapshot 4 and selected the working password agent at login. [Settings](updates4.png), [locked wake](wake4.png), [same session after unlock](returned4.png), [password dialog](postpause4.png), [Pause](postpaused4.png) and [Resume](postresumed4.png). Pause and Resume changed the actual saved state both before and after sleep. One suspend succeeded, zero failed. This tests the accepted 2D path. Native single-adapter VirGL and an entirely graphical Prime installation remain unproven.
- **Different kernels.** The two exact rc.5 recovery helpers ran on an earlier VM base with a second LTS kernel installed. Prime updated 7.3.9-1 to 7.3.9-2, then tried snapshot 15 on 7.3.9-1 with the boot partition read-only. The next boot returned automatically to 7.3.9-2. Finish removed the temporary boot entry and images, all seven original file hashes matched and the timer was active. Keep and ordinary restore were refused. Altering the manifest, kernel, startup image or receipt blocked both review and staging. A simulated interrupted copy allowed cleanup only for a verified unpublished prefix. Local evidence is in tests/vm/.work/guard-qa/kernel-frozen/evidence/.
- **ProBook input.** The driver aborted while tracking taps. Sean confirmed pointer movement, button clicks and two-finger scrolling after disabling taps, and a light tap did nothing. The saved change is reversible from Mouse & Touchpad on the installed rc.2. The backup is in ~/.config-backups/probook-touchpad-SaIGir6D/ on the laptop. The rc.5 guard matched the real laptop in an isolated check. It prevents Prime from enabling taps at login, reset or through Settings on the HP ProBook 450 G3 with the Synaptics pad and libinput 1.33.1-1.1. This avoids the failing path. The upstream driver is unchanged and the original input sequence was not reproduced.

The same stock VM then [upgraded to signed rc.5](upgraded5.png). The previous transaction had installed CMake. This run needed zero package upgrades and left snapshot 4 as the recovery target. The signature, seven file hashes, package database, [Settings controls](controls5.png) and title-bar plugin checked out.
On this stock installation the loader uses default @saved. Recovery review found snapshot 4 but correctly withheld Try once because the fallback entry was not pinned. Changed-kernel trial and automatic return were proved on the separate VM with an explicit default. Stock @saved support remains a release limitation. Both test guests are shut down.

## Versions and evidence

Sean signed both private tags. The desktop verifier accepted each exact tag in an isolated repository using the already installed public trust.

| Private tag | Commit | Bundle SHA-256 |
|---|---|---|
| v2026.12.2-rc.4 | f0cace05eca47b14bd1f2d5ab331c24fa8bd3bb6 | f47b17cc98c3c32a26239efde44fe8008a613f82be52ecd2856c04bd32bdd661 |
| v2026.12.2-rc.5 | f11a8d4301a1e20be4cf3f414eaec61919a99fc7 | 3d25abb3f6a3b733196ba63326371545a2684a1fe389debc521ec00e05f3b8a5 |

[Changes since v2026.12.1](files-from-v2026.12.1.txt) include 250 paths, 51 outside documentation. [Nine files changed after rc.4](files-from-rc4.txt). [Test counts by suite](tests.tsv) and [screenshot checksums](SHA256SUMS).

The Phase 1 run passed 610 checks on rc.4 and 630 on rc.5 across 19 suites each, plus 262 syntax checks each. All 20 commands exited successfully in each run. The rc.5 supplemental run passed 145 counted checks and a separate Spotlight provider script. The review fixture first rejected files created with a restrictive 077 umask. It passed all six checks with the expected 022 umask. The optional author-name scan was skipped. Virtual display DRI3 warnings were nonfatal.

## Boundaries and follow-up

The desktop is still on rc.3. Avoid Keep on this multi-kernel machine. Snapshot 274 has no verified boot copy and stays blocked. The new trial applies to supported systemd-boot and Btrfs setups with a pre-update capture and a successful boot of the updated default. It cannot rescue a machine that never boots the new kernel. Real power loss and a changed-kernel trial under enforced Secure Boot are unproven. The ProBook runs rc.2 with the local tap setting off.

The user service and path unit prime-phase1-observe read the latest receipt on login and replacement. The desktop now reports Automatic, 00:00–03:00 Detroit time, making December 20 the next eligible window if available. The ProBook is on a different schedule. The observer never installs, reschedules or restarts anything. It ignores manual, skipped, attention-only, empty and stale results. A new failed or broken nightly receipt records STOP and requests a Phase 2 pause. A successful nightly transaction with updates records PASS. Check ~/.local/state/prime/phase1-overnight/result.json before continuing work. An absent result means pending. The observer passed 11 fixtures. It cannot detect an overwritten receipt during logout or confirm a later boot by itself.
