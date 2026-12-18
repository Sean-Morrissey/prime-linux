# Phase 1 | Private candidate and ProBook gate

18 December 2026 · **Hold before the hardware upgrade.** The accepted split VirtIO 2D fallback passed nine locked resumes. The stable release signature, candidate hardware tests and recovery still need proof. Phase 2 has not started.

[Hardware checklist](hardware.md) · [Offline signing handoff](handoff.md) · [Screenshot checksums](SHA256SUMS) · [Previous rollback and forward test](../phase1-recovery/README.md) · [Earlier timer and panel evidence](../phase1-gate/README.md) · [VirGL isolation](../phase1-virgl/README.md)

## What changed

Local code revision `8d9bfb60e26c1bde2a295e8605d386908847f549` follows `2b942d1` and `d95ed16`. See [the seven paths in the fallback commit](candidate-files.txt) and [all 128 paths from the laptop release to the candidate](changes-from-probook.txt). These lists exclude this evidence package.

* The VM runner places a 2D VirtIO console alongside a separate VirGL device. The installed user environment generator selects that console and software rendering before login on a matching two-device KVM guest. It makes no selection on the ProBook.
* The existing resume hook refreshes the locked single QEMU display by briefly selecting 1440×900 and restoring 1280×800 with its prior refresh rate. The split profile works without a kernel log trigger. Recovery needs no terminal, compositor restart or automatic unlock.
* This keeps the console in 2D from login. Native VirGL context recovery and a single accelerated adapter remain unsupported. The kernel still reported VirtIO error 0x1203 on resume. Captures show a usable password prompt after a six-second wait. They cannot exclude a shorter blank interval.

## Verification

**458 passing checks in the 16 Phase 1 suites**, plus 256 syntax checks. This expands the previous 441 by four wake checks and thirteen graphics checks. These totals exclude VM operations and all unrelated suites.

| Suite | Passed | Suite | Passed |
| --- | ---: | --- | ---: |
| backends/arch/test-system-update.sh | 238 | tests/check-waybar-updates.sh | 17 |
| tests/check-update-aur-panel.sh | 7 | tests/check-titlebars.sh | 5 |
| tests/check-installer-exit.sh | 8 | tests/check-update-private.sh | 4 |
| tests/check-no-rewind.sh | 10 | tests/check-update-rewritten.sh | 4 |
| tests/check-wake.sh | 21 | tests/check-virgl.sh | 13 |
| tests/check-foundation-ui.sh | 15 | tests/check-menus.sh | 18 |
| tests/check-settings-app.sh | 36 | tests/check-static.sh | 40 |
| tests/check-first-session.py | 12 | tests/check-recovery.py | 10 |

The temporary QA signer signed tag `v2026.12.2-qa.8d9bfb60e` and the checksum manifest. Its private key was discarded. A fresh verification checkout accepted the tag with the QA public key using both the previous and candidate verifiers. Normal Prime trust refused it. A modified checksum manifest failed verification. The QA bundle is limited to disposable guests.

Each guest used a private local mirror, an explicit QA verification key for the candidate, a Prime-only update and a separate system component installation. The installed generator matched the candidate. The two release baselines were verified before moving forward. This proves a test-signed transition. The end-to-end stable unattended path remains open.

### Console captures

All three guests ran UEFI KVM, CachyOS 7.3.9-1, a split VirtIO display and virtual Ethernet. The two fresh guests used a cached Arch base with CachyOS repositories. Prime was selected at the login screen. A stock ISO clean install, Wi-Fi and the physical GPU require separate tests.

| Starting point | Before sleep | First lock and return | Second lock and return | Third lock and return |
| --- | --- | --- | --- | --- |
| Existing d95ed16 test guest | [Desktop](autowake-start.png) | [Lock](autowake-wake1.png) · [Return](autowake-open1.png) | [Lock](autowake-wake2.png) · [Return](autowake-open2.png) | [Lock](autowake-wake3.png) · [Return](autowake-open3.png) |
| Fresh v2026.12.1 guest | [Desktop](private-upgrade-start.png) | [Lock](private-upgrade-wake1.png) · [Return](private-upgrade-open1.png) | [Lock](private-upgrade-wake2.png) · [Return](private-upgrade-open2.png) | [Lock](private-upgrade-wake3.png) · [Return](private-upgrade-open3.png) |
| Fresh v2026.12.0 guest matching the ProBook release | [Desktop](probook-base-settled.png) | [Lock](probook-base-wake1.png) · [Return](probook-base-open1.png) | [Lock](probook-base-wake2.png) · [Return](probook-base-open2.png) | [Lock](probook-base-wake3.png) · [Return](probook-base-open3.png) |

Deep sleep and resume times on 18 December in UTC. Each guest kept its boot and compositor process across all three cycles. Each prompt was inspected before entering fixture credentials. The session, bar, dock and title bar plugin were active afterward. The three guests were powered off.

| Guest | Compositor PID | Sleep → resume | Sleep → resume | Sleep → resume |
| --- | ---: | --- | --- | --- |
| Existing | 666 | 16:23:15 → 16:23:16 | 16:24:28 → 16:24:29 | 16:26:21 → 16:26:22 |
| v2026.12.1 | 1034 | 16:25:04 → 16:25:05 | 16:26:27 → 16:26:28 | 18:18:53 → 18:18:54 |
| v2026.12.0 | 1037 | 18:30:08 → 18:30:10 | 18:33:00 → 18:33:01 | 18:33:48 → 18:33:49 |

## Physical baseline only

The HP ProBook 450 G3 runs stable v2026.12.0 at `6899f8d`. Sean found snapshot 37 dated December 18 in the review, which offered Btrfs Assistant. No restore occurred. Read-only checks confirmed UEFI, separate Btrfs root and home subvolumes on one filesystem, VFAT boot, matching default entry and supported mount and boot selectors. The one-boot helper is absent. Snapshot 37 cannot establish one-boot recovery.

Hyprland 0.57.2 aborted during a libinput 1.33.1 touchpad tapping assertion. The replacement session used Safe Mode and a generated runtime file. Reloading did not leave Safe Mode. The regular logout action failed according to Sean. Its Lua dispatcher requires Prime to be loaded, a possible explanation to reproduce. Sean restarted and confirmed the banner disappeared. Read-only checks then found normal mode, the generated flag clear, no configuration errors, 114 bindings, active bar, dock and title bars, and full Wi-Fi connectivity without active Ethernet. No configuration was edited. The built-in Synaptics pad remains enabled. The crash trigger and a durable fix remain open.

No physical screenshots were collected. The earlier desktop sleep was on v2026.12.1 using Ethernet. Neither machine has run this candidate. The earlier rollback, timer and panel tests used other revisions. Repeat these checks and the Settings, search and dock click-through on the final signed revision before closing Phase 1.
