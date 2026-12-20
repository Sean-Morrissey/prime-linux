# ProBook verification · paused before upgrade

**Do not proceed while the hold is active.** This is the sequence for a future supervised session. Complete one step and check its result before moving to the next. Keep the mouse available. Leave tap-to-click unchanged unless Sean chooses otherwise.

## Already observed on v2026.12.0

* Settings → Updates → System snapshots showed #37 dated December 18. Undo found #37 and offered Open Btrfs Assistant. Nothing was restored.
* A touchpad input crash triggered Safe Mode. After a user restart, normal Prime returned with working Wi-Fi, bar, dock, title bars and no configuration errors. The user reported that Log out had failed.
* Candidate hardware sleep count is **0/3**. The previous release reboot does not count as a candidate test.

## Conditions to resume

1. Obtain Sean’s go to resume after [offline signing and verification](handoff.md). Confirm the precise update source and revision before any installation. Repeat the recovery and forward test in a disposable guest with that exact build.
2. Verify a separate current backup, a tested independent rescue path, AC power, saved work and a clean normal session. Check the touchpad crash and the failed logout separately. Record the running build, active Wi-Fi without Ethernet, graphics and boot health.
3. Create and verify a fresh pre-change system snapshot. Record its number and date. Confirm how to recover the desktop layer separately. A root snapshot excludes the Prime checkout in home. Snapshot 37 alone cannot trial the new recovery helper.

## Signed candidate checks

1. Use the supervised private update path. Confirm signature acceptance, the exact candidate commit, installed system components, update result and absence of pending repair. Verify the automatic update path separately.
2. Restart once. Confirm normal login, display, title bars, top bar, dock and the exact build. Confirm Wi-Fi reconnects automatically and a fresh online request succeeds without Ethernet. Record the elapsed time and any manual intervention.
3. Lock from the graphical power menu. Confirm the desktop is concealed and authentication is required. Unlock locally and confirm the same session returns.
4. Sleep once, wake, check the visible password prompt before input, then unlock. Check the original session, display, Wi-Fi reconnection and live connectivity. Record times and results. Repeat individually for cycle two and cycle three, stopping after any failure.
5. With matching installed recovery helpers, verify the new **Prime: before update** snapshot associated with a real supervised package change. Check that startup files match and the package difference is identifiable. If no eligible package transaction occurred, leave this test pending.
6. In Settings → Updates → Undo the last update, verify the expected number, date and **Try once**. With separate confirmation, stage the trial and restart once. Check the expected older package state, retained home data, working display, Wi-Fi and paused updates.
7. If the trial is healthy and Sean approves making it the default, choose **Keep this system**. Reboot and verify persistence. For an intentional return without keeping a healthy trial, restart and choose **Finish recovery** on the original system. That return alone does not prove forward updating.
8. From the kept rollback, reapply the approved package update. Reboot, check the target package versions, session and Wi-Fi, then verify update scheduling and absence of pending recovery. Record the desktop layer revision separately.
9. Repeat applicable checks on Sean’s desktop and a clean install. Include the update and AUR panel, title bars and Settings, search and dock entry points. Collect consented, redacted screenshots and test counts for the gate report.

## Stop conditions

Stop on an unexpected version, signature failure, unavailable backup or rescue path, mismatch in snapshot or startup files, a manual-only restore offer, missing lock, blank display, repeated Safe Mode, lost session, Wi-Fi failure, or pending repair. Keep the current session open if possible. Record the last successful step and visible error without secrets. Do not force a restart, keep a failed trial, manually restore, bypass trust or continue to the next cycle.
