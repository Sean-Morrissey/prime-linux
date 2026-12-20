# Phase 1 verification · 19 December 2026 UTC

**Gate open.** The desktop runs private rc.3 and the ProBook runs rc.2. The dual-kernel guard and the virtual machine password dialog fix are unsigned local changes. Neither physical machine has them. No push, release or Phase 2.

See [the earlier hardware report](../phase1-rc2/README.md) for versions, signed upgrades, the two physical three-cycle wake tests, desktop trial and return, ProBook permanent rollback and forward update. The [nine implementation and test paths](changes.txt) have [source digests](source.sha256) relative to the project root. The evidence directory includes [21 screenshots with checksums](SHA256SUMS) and [individual test results](tests.tsv).

## Signed rc.3 on a fresh disk

The stock CachyOS 261123 image matched its local SHA-256 sidecar, bb9d4c4091ef6445e78f1a67052d9d3f22bdff2608f3b2e226bac99bb0b708ec. This comparison does not independently authenticate the ISO. Calamares [targeted a blank virtual disk](summary.png) and [finished](progress3.png) with Btrfs, KDE Plasma and systemd-boot. The installer defaulted to Limine. This run chose systemd-boot to match the recovery path under test. The installed kernel was 7.3.9-2-cachyos. Only the disposable VM had a test account, SSH fixture, scoped NAT firewall exception and passwordless test sudo rule.

The private bundle matched SHA-256 224bb22138bc4b92e1ede6bddb90f15a8067f40f8f25be4027987db0f5f512ee. The release verifier accepted e2bdf8b3593cf4e50c06d1a2802a9a4be343e7ef before and after installation. The first noninteractive install stopped at sudo before installation. The retry ran install.sh --yes in a guest terminal. This proves the installed layer on a graphical stock base. A terminal-free Prime installation remains unproven.

After a VM reboot, [the login chooser](chooser.png) offered both Plasma and Prime. Prime reached [Welcome](primefirst.png). The test finished setup, skipping optional choices, then opened Settings from the [dock](dock.png). [Undo search](search.png) opened [Updates](updates.png) with Automatic and 03:00–06:00. [Snapshots](stocksnap.png) showed a timeline entry. [Undo](pending.png) correctly had no update to restore. [What's waiting](whatwait.png) reported up to date, with a static “Checking for updates” heading still visible. A top-bar Sleep changed QEMU state to suspended. Wake showed [the password prompt](stockwake.png) and authentication returned to [the same Settings page](stockreturn.png). This was a 2D virtio guest.

### Authorization failure and local correction

After wake, Pause left [Settings waiting](pausecheck2.png) while pkexec was alive. Hyprpolkit logged a GBM allocation failure and failed to create the prompt. No pause was recorded. The timing alone does not establish that suspend caused the allocation failure. Starting the KDE agent in that guest brought up a real password prompt and Pause succeeded. The new prime-auth-agent helper then selected the installed KDE service in the same guest. [Resume authentication](testhelper.png) succeeded and [Settings confirmed resumption](resumed.png). The backend reported auto, unpaused, 3–6 and an active timer before shutdown.

The local session startup selects KDE's agent on KVM when a 2D virtio device is detected. The package check requests polkit-kde-agent there. Physical systems retain their existing agent. Missing KDE executable or failed service startup uses the prior provider. This check did not install a newly signed build, test the new login sequence end to end or prove that a fallback provider always renders.

## Signed rc.3 unattended VM run

A separate overlay ran the signed updater under its systemd service in a [locked session](nightly-locked.png). Test preparation used a signed older libzip, moved the previous attempt timestamp aside and set a temporary 12-second timer trigger for this boot. The 19–23 UTC guest window, lock/idle checks, updater and clock were unchanged. This exercises scheduling and installation under controlled conditions. The physical desktop's normal cooldown and overnight timer still require observation.

On Dec 18 at 22:54:09 UTC the service started. Snapshot 12 preceded the transaction. CMake 4.5.1-1 became 4.5.2-1 and libzip 1.11.4-2 became 1.12.1-1. The 22:54:16 nightly receipt recorded success, two updates and no restart requirement. A verification [reboot](nightly-greeter.png) retained both versions. The snapshot retained both older packages, was read-only and qualified for a trial. The signed checkout, package database, network, timer, title bars, bar and dock passed. The [desktop showed the update notification](nightly-returned.png).

## Recovery and physical checks

On another overlay, the local helper rejected snapshot 7 after the kernel inventory changed. With kernels 7.3.9-1 and 6.18.68-1, an explicit LTS loader and an older root present, trial 12 booted the older libzip. Keep was absent and a direct request returned status 3, preserving the default and snapshot count. Restart selected the updated root with libzip 1.12.1-1. Finish removed the temporary entry and hold. Services were active. The guard also treats extra explicit entries, including those retained after an earlier Keep, as ineligible for another permanent switch. The following images use fictional snapshot 42 in Xvfb — [mismatch](kernel-mismatch.png), [one-time trial](one-time-trial.png) and [return](returned-system.png).

Sean verified the desktop's pending Chrome update and supplied a screenshot showing snapshot 278 at 17:12. No personal screenshot was copied. Chrome and live update settings were left alone. The physical control audit remains partial. On the installed desktop rc.3 avoid Keep with multiple kernels. Snapshot 274 remains blocked. Safe refusal is proven. Restoring across kernel changes is still unsupported.

On the ProBook, the original root's journal was inspected read-only in a private mount namespace. The Dec 18 crash was an abort at evdev-mt-touchpad-tap.c line 1367 in tp_tap_handle_state, where the tap finger count exceeded the total finger count. The laptop runs libinput 1.33.1-1.1 and Hyprland 0.57.2-5.1 with a Synaptics touchpad. The legacy keyword command was unsupported. Prime's Lua-aware helper successfully switched tap-to-click off and back on in memory. The compositor and lock processes stayed the same and configuration errors remained empty. No persistent input change was made. Six settings tests cover precedence and undo. No touch event recording or reproduction establishes a driver fix.

## Verification and next gate

The 19 suites recorded 610 passes, plus 262 syntax checks. All 20 child commands returned zero. The enclosing execution session returned 143 after the final output. Counts were rechecked from the individual logs and recorded exits. Xvfb emitted DRI3 warnings. The isolated work directories are tests/vm/.work/{stock3,schedule3,guard-qa,extra-suites,final-extra}. All three guests stopped.

Before closing, sign and retest the local changes through the private process, including first-login authorization and post-wake controls. Resolve changed-kernel recovery and the touchpad failure, complete the physical control audit and verify a real unattended desktop transaction and subsequent boot. The earliest eligible scheduled window following the documented manual run is Dec 20, 03:00–06:00 Detroit time, provided the computer is available and eligible. No watcher or forced live run was added. Phase 2 remains on hold.
