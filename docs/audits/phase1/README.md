# Prime Linux Phase 1 · hold for recovery and hardware proof

December 17, 2026 in Detroit · December 18 UTC. This is a local engineering candidate. No release, signature, push or deployment. The daily desktop remains on the signed stable-managed release `v2026.12.1` at `39394c5`. Its working tree remained clean. The isolated branch `foundation/phase-1` has no remotes. Its runtime code is at `71f2cf7`, with three additional test assertions at `9454c16`.

## Release decision

| Priority | Risk to the owner | Evidence and remaining work |
| --- | --- | --- |
| Blocker | A blank screen after sleep leaves the owner unable to unlock. | QEMU reached suspended state and the kernel logged deep sleep entry and exit. The lock process and virtual network returned, but the display stayed inactive. Reproduced with both virtio-vga-gl and virtio-vga. The kernel logged virtio GPU response 0x1203. A separate s2idle attempt also failed to demonstrate a usable screen. [Failed wake](resume.png). Compare with another guest kernel and test the actual hardware before changing power defaults. |
| Blocker | A restored system can lose its ability to take the next safety snapshot. | A manually cloned root booted with its nested snapshot store absent. Prime correctly refused the next installation. Reattaching the store and resetting the test retry timestamp let the automatic service update forward. Prove this through the supported graphical restore workflow, including another boot of the repaired root. |
| Blocker | Boot, Wi-Fi and graphics might regress on real hardware. | The guest used a virtual wired connection, systemd-boot, Btrfs with separate home, an EFI partition, one CachyOS kernel and no Secure Boot. Sean's desktop has Secure Boot and a second kernel. A real Wi-Fi reconnect, driver update, physical suspend and resume, and fault recovery are open. |
| Blocker | End users cannot yet receive this candidate as a verified update. | The previous signed release transition passed. The candidate was transferred as an unsigned local Git bundle on a separate test branch. No signing keys accessed. Test delivery to this candidate only after explicit release authorization. |
| High | Updater checks have boundaries. | File inventory rejects disappearance of a previously recorded startup image or configuration, including legitimate rotations. It cannot prove bootability or a working GPU. Test rotating UKIs, legitimate kernel removal, power loss, and boot partition changes before release. |
| High | A firewall retry can fail, and there is a window before the first reboot. | Setup reports pending protection after a kernel replacement. The one-time retry succeeded in the clean guest and skipped on the next boot. Failed retry notification, a full uninstall of the new greeter and changes to an existing desktop still need live verification. |

## Evidence by build

All images below are captures from disposable guests. The clocks in the images show UTC. No personal desktop captures were taken. These were three separate overlays of the same cached minimal test base, built with Arch base packages, CachyOS repositories and linux-cachyos. The guest reports Arch Linux in os-release. These runs do not validate a consumer ISO installer or a stock KDE installation.

1. **Existing installation.** Installed `v2026.12.0` at `6899f8d`. The release installer printed success despite an SDDM dependency conflict. For this guest only, provisioned greetd with an initial test session. Advanced a guest-local stable-managed source to `v2026.12.1`, verified its release, and ran the real Prime updater. The installed checkout reached `39394c5`, the bar and dock were active, and hyprbars loaded. [Signed transition](transition.png).
2. **Recovery rehearsal at d3503b2.** Installed the local candidate over that guest and compared the installed updater with the checkout. Ran the noninteractive nightly engine directly with an extra package request. It took snapshot 3, installed tree 2.3.2-1 and upgraded libzip 1.11.4-2 to 1.12.1-1. The recovery verifier accepted 3 before boot configuration changed. Used a writable Btrfs clone, adjusted its root mount and selected a one-shot systemd-boot entry. The clone booted on the older libzip without tree. The home sentinel survived. The missing nested snapshot store stopped the first service attempt. After the intervention above, the real systemd service created snapshot 6, updated libzip to 1.12.1-1 without prompts, and passed package and boot checks. The verifier accepted 6. The service was started manually with a widened test window and zero idle threshold. The normal next boot returned to the original updated root with tree and the sentinel intact. No timer-driven overnight run, kernel rollback or automatic recovery was demonstrated. [Native power menu](power.png).
3. **Fresh install at a245e90.** Started with no display manager and no Prime installation. The existing SDDM package conflict involved xf86-input-libinput and xorg-server. The installer used ReGreet under Cage on Wayland. Selected Prime, authenticated through the greeter and confirmed the remembered session. Title bars loaded after the first login build. Found UFW inactive despite a success message and verified that a retry after reboot worked. The plain virtual GPU reproduced the failed deep wake. [Session choices](choices.png).
4. **Fresh install at 71f2cf7.** Installed with `install.sh --yes` on a new overlay. A kernel replacement left the running kernel without its modules. Setup reported the pending firewall and the one-shot unit successfully applied it on first boot. UFW remained active on the next boot, when the service skipped because its marker was gone. The installed updater matched the candidate. Both sign-ins reached Prime with the update timer active, full network connectivity, the user session, bar and dock active, no Hyprland config errors, and hyprbars loaded after the initial build. A session lock reached the password screen and the fixture account unlocked successfully. The native Updates menu opened the exact Settings page. Undo showed the empty recovery state. The graphical check ran separately and returned an empty result. No destructive power action or real AUR installation was initiated from the menu.

[Returning login](second-login.png) · [First session with title bars](ready.png) · [Lock screen](locked.png) · [Updates menu after unlock](updates.png) · [Settings page](final-settings.png) · [Undo with no prior update](undo.png) · [Check result](checked.png)

## Test record

**391 passing checks** across 13 suites, plus syntax validation of **248 files**. These are top-level assertions and suite-reported totals. Nested self-tests, VM observations and earlier retries are excluded. No final suite failures or skips. The separate VM wake failure remains a release blocker.

| Command relative to checkout | Passed |
| --- | ---: |
| bash backends/arch/test-system-update.sh | 228 |
| bash tests/check-foundation-ui.sh | 13 |
| bash tests/check-installer-exit.sh | 7 |
| bash tests/check-menus.sh | 18 |
| bash tests/check-no-rewind.sh | 10 |
| bash tests/check-settings-app.sh | 36 |
| bash tests/check-static.sh | 40 |
| bash tests/check-titlebars.sh | 5 |
| bash tests/check-update-aur-panel.sh | 7 |
| bash tests/check-update-private.sh | 3 |
| bash tests/check-update-rewritten.sh | 4 |
| bash tests/check-waybar-updates.sh | 13 |
| python3 -B tests/check-first-session.py | 7 |

Run the suites from an isolated home with a private runtime directory and no inherited display or desktop bus. GTK tests used Xvfb. The updater suite uses fake package tools and temporary roots. The initial updater regression run failed 20 checks. GUI suites initially failed with blocked display sockets and passed under Xvfb. The private-source test exposed missing terminal-only sign-in guidance, now restored alongside graphical help. The separate syntax command was `bash tests/check-syntax.sh`. All three VMs were powered off and their disposable overlays removed. Local test logs and temporary helpers remain in ignored `tests/vm/.work/`. The report and image checksums travel with the branch.

## Review and remaining gate

Review each path before any desktop sync. The existing desktop is the source of truth. The only v2 planning changes are `~/Projects/prime-linux.os-v2/docs/foundations/QUEUE.md` and `HANDOFF.md` in that directory. At base `e1ff833` the private checkpoint `~/.local/state/prime/foundation/P01-e1ff833/{manifest.json,pending.tar}` preserved 19 modified and 35 new paths. Restoring all 54 into a disposable clone matched the file digests, modes, types, binary diff and untracked list. Archive SHA-256 is `706f0c22d2d3737396e4b9d1e9b0b1be4230bf76d0d840b5d10681a44d7eb567`. The v2 queue now reports 1 of 37 historical tasks done. No v2 work was merged into this branch. The workstation log is `~/Prime-Workspace.md`.

The candidate keeps existing login managers and adds a Wayland login option for bare installations when SDDM cannot be installed. It adds explicit update-source failures, protects active transactions from the panel Stop button, shows community package versions before approval and keeps the original recovery reference through repairs. The package checks still depend on the provider's exit status. Complete Settings, search and dock click-through, AUR builds, a genuine overnight cycle, and the remaining hardware and recovery tests are open. No desktop synchronization, release, or Phase 2 work is authorized by this checkpoint.

### Exact candidate paths against v2026.12.1

- `backends/arch/test-system-update.sh`
- `install.sh`
- `layer/bin/prime-context`
- `layer/bin/prime-panel`
- `layer/bin/prime-power-menu`
- `layer/bin/prime-security`
- `layer/bin/prime-system-settings`
- `layer/bin/prime-titlebars`
- `layer/bin/prime-uninstall`
- `layer/bin/prime-update`
- `layer/bin/prime-updates-count`
- `layer/bin/prime-updates-settings`
- `layer/default/elements.json`
- `layer/system/install-system.sh`
- `layer/system/login/prime-greetd.conf`
- `layer/system/login/prime-greetd.toml`
- `layer/system/security/prime-security-retry.service`
- `layer/system/updates/prime-system-update`
- `tests/check-foundation-ui.sh`
- `tests/check-installer-exit.sh`
- `tests/check-titlebars.sh`
- `tests/check-waybar-updates.sh`

The evidence directory adds this README, [SHA256SUMS](SHA256SUMS) and the 11 PNG files enumerated there.
