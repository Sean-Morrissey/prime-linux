# Prime Linux · Phase 2 handoff to Claude Code (Opus 5.5)

19 December 2026 UTC · **Phase 1 closed for private development. Phase 2 started.**

Claude Code owns everyday design, implementation, tests, evidence and progress reports. Codex is available only for hard bugs and independent final gate audits. For a hard bug, send the revision, minimal reproduction, expected and actual behavior, failing test and sanitized evidence. For the audit, supply the exact diff, control inventory, test logs, screenshots and remaining risks.

## Start here

- Work in `~/Projects/prime-linux.foundation` on **`settings/phase-2`**. The source baseline immediately before this document was **`f5e204506776acae57f6ad9d14aaee789882be29`**. The tree was clean, including staged and untracked files. The only addition in the handoff commit is this file. Recheck with `git status --short --branch`, `git rev-parse HEAD` and `git diff --stat f5e2045..HEAD`. Preserve subsequent work.
- The Settings implementation is `6814d3e`. The following commit `f5e2045` documents the stock boot loader limitation. The signed builds predate both. No Phase 2 changes have been deployed.
- **First action** — check the desktop receipt below, then inventory the Settings controls and start Wi-Fi. No waiting for an overnight run.
- Read `~/AGENTS.md`, `~/Prime-Workspace.md`, `~/Prime-Product-Constitution.md`, [README](README.md) and [desktop sync](docs/DESKTOP-SYNC.md). Append a dated entry to the workstation AI work log for changes, with agent, paths, outcome, verification and pending items. Keep private content and raw logs out.

### Operating rules

1. No push, public release or signing without Sean's explicit approval. Sean handles private signatures. Never access signing assets, change trust, touch Hermes, personal content or Windows partitions. Keep private builds, keys, raw logs and machine data out of Git. Leave the live install `~/.local/share/prime-linux` alone until an approved signed test. No disruptive live actions without Sean.
2. Sean's desktop leads. Prime follows with **individual file approval**. Preview with `python3 tools/sync-desktop.py --list` then `python3 tools/sync-desktop.py --only <relative-path>` for each intended file. Review both sides before any approved import. Never bulk-sync the installed desktop into this branch.
3. Free, MIT, 80% Mac ease and polish, 20% Windows familiarity, full CachyOS power. One Settings app. No required terminal or Rofi fallback for core flows. A dead button, missing setting, misleading success or silent no-op is a bug. Preserve accessibility, undo and signed update safety.
4. **Credit guard** — record the available usage meter at the start and end of each gate. Report gate spend, units, source and running total, including delegated work where metered. If absent, report “unavailable” and explain the gap. Never estimate spend from test counts or treat missing data as zero. Get approval before new spending.
5. At each gate report the tested commit and environment, exact files changed, tests passed/failed/skipped, screenshots, proven and unproven behavior, rollback path, spend and next step. Stop at the Phase 2 gate for Sean. Phase 3 is outside this handoff.

### Overnight check runs in the background

On the **desktop**, read `~/.local/state/prime/phase1-overnight/result.json` before work and at gates. It was absent at handoff. The user path/service `prime-phase1-observe` reads update receipts on replacement or login. Its `observe.py` passed 11 fixtures. Leave it and the updater schedules unchanged. Desktop hours were 00:00–03:00 Detroit, ProBook 03:00–06:00.

**Pause Phase 2 only for a recorded nightly failure** (`phase2=STOP`, `mode=nightly`, `status=failed` or `broken`). Preserve the receipt and report it to Sean. A PASS records a successful nightly transaction with updates. Pending, offline, missing, stale, manual, skipped, attention-only and zero-update observations do not block work. Never force an update to get a receipt. The observer cannot verify the next boot or recover a receipt overwritten during logout.

## Phase 1 gate and limits

Use the [closing report](docs/audits/phase1-close/README.md) over older interim “open” reports. Sean moved the live overnight observation out of the gate. This is a private development decision. Public release remains unauthorized.

| Evidence | What was proved and where it stops |
|---|---|
| [Physical machines and build history](docs/audits/phase1-rc2/README.md) | Both passed signed updates, reboot, authenticated unlock, three deep sleeps each on rc.2, automatic network return, title bars, top bar and dock. Desktop now runs rc.3. Snapshot #278 booted once with older packages and returned to the newer root via Finish recovery. Avoid Keep on this multi-kernel desktop. #274 lacks verified boot images and stays blocked. ProBook now runs rc.2. Its earlier #52 trial, Keep, reboot and forward update passed. **Neither physical machine runs rc.5.** |
| Update controls | Dock, search, pending packages, snapshots, update and supported recovery paths exercised. Ten ProBook policy/hour/pause changes matched backend reads with the admin connection and the original configuration was restored. One native password run passed, a repeat timed out. Recheck native prompts and state after reload. |
| ProBook input | HP ProBook 450 G3, Synaptics, libinput 1.33.1-1.1. Tap-to-click is disabled locally after a driver abort. Pointer, physical clicks and two-finger scroll passed. Keep taps off. rc.5 guards login, reset and Settings on matching hardware. The isolated match passed. The driver defect remains unresolved. |
| [Fresh install and controlled nightly run](docs/audits/phase1-followup/README.md) | Stock CachyOS VM install with Prime installed via command line. A controlled nightly upgrade ran in a VM. Signed rc.4 passed login, locked wake and real Pause/Resume with the accepted 2D path. Stock VM accepted signed rc.5, seven file hashes and controls passed, no package updates were needed. No post-rc.5 reboot there. Native single-adapter VirGL and a fully graphical Prime installation remain unproven. |
| Stock systemd-boot `default @saved` | Snapshot #4 was recognized. Only manual recovery via Btrfs Assistant was offered because the fallback was unpinned. No restore performed. Preserve the refusal of Try once. Never bypass it or change the boot default to make a test pass. |
| Changed kernel | A separate explicit-default UEFI VM ran the two rc.5 helpers with LTS present. 7.3.9-1 → -2 → #15 trial on -1 with read-only boot partition → automatic return to -2 → Finish. Seven hashes matched, timer active, Keep and ordinary restore refused. Requires verified pre-update images and a successful boot of the updated default. First-boot failure, real power loss and enforced Secure Boot with changed kernels remain unproven. |

Sean signed private `v2026.12.2-rc.4` at `f0cace05eca47b14bd1f2d5ab331c24fa8bd3bb6` and `v2026.12.2-rc.5` at `f11a8d4301a1e20be4cf3f414eaec61919a99fc7`. Both verified against existing public trust. See the closing report for bundle hashes, [changes since v2026.12.1](docs/audits/phase1-close/files-from-v2026.12.1.txt) and [nine paths since rc.4](docs/audits/phase1-close/files-from-rc4.txt). Private tags may be absent from this checkout.

## Phase 2 baseline

[Navigation report](docs/audits/phase2-settings/README.md) · [Grouped sidebar](docs/audits/phase2-settings/grouped.png) · [Focused schedule row](docs/audits/phase2-settings/schedule.png)

`6814d3e` changed `layer/bin/prime-system-settings` and `tests/check-update-ui.sh`. Home sits above five groups. Enter or a filtered page selection opens the matching page, highlights and focuses the row without activating it. Clearing search clears the highlight. Unavailable targets show a message. All registered titles and aliases were checked against page routing, and Xvfb verified focus on 15 actual widgets with fixtures. Keep live network, user and device names out of the index.

**26 page builders, 53 exact row titles on 15 pages, 11 pages without exact row targets.** This table is the full `ROW_TARGETS` inventory at handoff. A dash means no exact target yet. Existing controls beyond this list still need inspection. Search coverage alone proves no backend action.

| Group | Page and builder ID | Indexed controls |
|---|---|---|
| Standalone | Home (`home`) | — |
| Connections | Wi-Fi & Network (`network`) | Wi-Fi, Choose a network, Hotspot |
| Connections | Bluetooth (`bluetooth`) | Bluetooth |
| Connections | Printers (`printers`) | — |
| Devices | Sound (`sound`) | Volume, Mute, Microphone level, Microphone off, Play sound through |
| Devices | Displays (`display`) | Night light, Night light warmth, Brightness, After a screenshot |
| Devices | Mouse & Touchpad (`mouse`) | Pointer speed, Tap to click, Natural scrolling |
| Devices | Keyboard (`keyboard`) | Repeat delay, Repeat speed, Every keyboard shortcut |
| Devices | Camera & Microphone (`camera`) | — |
| Devices | Power & Battery (`power`) | Lock screen after, Sleep after, Turn off display after, Keep awake, Power mode |
| Personalization | Appearance (`appearance`) | Frosted blur, Corner rounding, Animations, Window layout |
| Personalization | Dock (`dock`) | Show the dock, Position, Size |
| Personalization | Top Bar (`bar`) | Show the weekday, Show the date, Show seconds, App icons, Workspaces, Now playing, Processor, memory and graphics use, Restart the bar |
| Personalization | Notifications (`notifications`) | Do not disturb, Open the notification centre |
| Personalization | Accessibility (`accessibility`) | Reduce motion, Screen reader, High contrast, Pointer size, Text size |
| Apps and accounts | Apps (`apps`) | Change the default apps, App Store |
| Apps and accounts | Users & Accounts (`accounts`) | — |
| Apps and accounts | AI Assistant (`assistant`) | — |
| Apps and accounts | Gaming (`gaming`) | — |
| System | Updates (`updates`) | Install updates, Update window starts, Update window ends, Pause automatic updates for 7 days, Undo the last update, System snapshots, What's waiting, Update everything |
| System | Privacy & Security (`security`) | Firewall, Get a file back |
| System | Storage & Backup (`storage`) | Back up now, Backup drive, Open a backup, Trash, Get a file back |
| System | Date & Time (`datetime`) | Time zone, Set the time automatically, Date and time, 24-hour time |
| System | Language & Region (`region`) | Language, Formats, Keyboard layouts |
| System | Processor (`processor`) | — |
| System | Graphics (`graphics`) | — |
| System | About & Help (`about`) | — |

## Build order and definition of done

For every item, inspect existing handlers first. Complete the action in Settings, add exact search terms, verify the real backend state after reload, and test keyboard access, cancellation, errors and unavailable hardware. Show an actionable explanation when unsupported. Restore the initial state after testing. Include regression tests and sanitized screenshots for each item. These are implementation steps within Phase 2.

| Order | Task | Done when |
|---|---|---|
| 1 | Inventory and routing | Map every visible control, including conditional rows and subdialogs, to page, handler, backend readback, search aliases and test. Record gaps in the Phase 2 audit directory. Cover all eligible rows, ambiguous terms, absent controls, Enter, clear and focus without accidental activation. Extend this inventory as controls land. |
| 2 | Wi-Fi & Network | Inspect `p_network` and `prime-wifi`. Scan, join secured/hidden networks, retry a bad password, disconnect, reconnect and forget. Verify saved networks, hotspot and VPN state, no adapter and cancellation. No passwords in logs or fixtures captured from users. |
| 3 | Bluetooth | Replace the core pairing handoff to `blueman-manager` with an in-app scan, pair, confirmation, connect, disconnect, reconnect and forget flow. Verify a real peripheral, rejected pairing, timeout and disabled radio. |
| 4 | Sound | Preserve existing volume, mute, routing and per-app controls. Add output test and live input/output meters. Verify device selection, mute, unplug, no source and capture stopping on exit. |
| 5 | Displays | Bring arrangement and rotation into Settings from `nwg-displays`. Confirm positions, mode, scale, refresh, brightness and Night Light warmth/schedule. Test Keep, immediate undo and automatic timeout restoring a usable prior layout on two displays, including unplug. |
| 6 | Notifications | Extend Do Not Disturb and history with Focus, quiet hours spanning midnight and per-app controls. Verify delivery, suppression, exceptions and scheduled return with real test notifications. |
| 7 | Users & Accounts | Verify local account creation, role changes, password change and removal in a disposable system. Protect the last administrator and active account. Check authorization denial, cancel and persistence. |
| 8 | Apps | Verify installed app list, default browser/file associations and startup add, disable and remove after login. Handle missing apps and broken links. Keep the full storefront in Phase 5. |
| 9 | Date & Time | Verify automatic and manual time, zone and format, authorization and refresh across Settings and clock. Use a disposable guest for clock changes. |
| 10 | Language & Region | Turn the locale readout into a working language and format picker. Verify supported and missing locales, layout links, persistence and honest sign-out guidance. |
| 11 | Storage & backup | Reconcile usage with mounted volumes. Test backup destination, backup, restore of a disposable file, full/offline media and safe cancellation. Distinguish file history from system rollback. Preserve the recovery restrictions above. |
| 12 | Power & Battery | Test profiles, dim/lock/sleep/display timers, Keep awake and lid behavior on AC and battery. Verify lock before sleep and network after wake. Hide or explain laptop-only rows on desktops. |
| 13 | Keyboard | Test layouts and repeat settings. Record, detect conflicts, cancel, replace, remove and reset shortcuts. Verify bindings after reload and protect essential navigation. |
| 14 | Accessibility | Verify actual effects and reversal for text and cursor size, contrast, motion, magnification, reader and keyboard access. Check focus order and labels. Keep the broader Phase 8 work separately tracked. |
| 15 | Top Bar & clock | Add a discoverable destination and exact rows. Verify item visibility/order, clock formats, date and seconds, persistence and reset. Keep the bar reachable. |
| 16 | Remaining pages and integration | Close every untested row from step 1, including Home, Printers, Camera & Microphone, Mouse & Touchpad, Appearance, Dock, AI Assistant, Gaming, Updates, Privacy & Security, Processor, Graphics and About & Help. Test native authorization, missing helpers and empty states. Verify dock, Super+I and Spotlight reach the intended destinations. |
| 17 | Phase 2 gate | Run the suites below. On Sean-approved signed builds verify upgrade from the previous signed release, clean install and Sean's desktop, plus ProBook hardware-specific controls. Click every control and compare backend state. Attach evidence and itemize exceptions. Any dead button or missing setting keeps the gate open. Request Codex's independent final audit, then report to Sean and stop. |

## Test record and commands

These are historical runs. Always report the revision you actually tested. [Per-suite results and relative script paths](docs/audits/phase1-close/tests.tsv) are the executable list for the first three rows.

| Build or run | Recorded result |
|---|---|
| rc.4 (`rc4-verified`) | 610 passes across 19 suites plus 262 syntax checks. All 20 commands exited zero. |
| rc.5 (`rc5-gate`) | 630 passes across 19 suites plus 262 syntax checks. All 20 commands exited zero. |
| rc.5 (`rc5-supplement`) | 14 commands, 145 counted passes plus the successful Spotlight provider script. Desktop review passed with umask 022 after a 077 fixture failure. Optional author scan skipped. |
| Phase 2 navigation | Final run had 59 update/navigation checks, 36 Settings checks and 262 syntax checks passing. Earlier pass also covered 15 foundation UI, 18 menus, 40 static and the Spotlight provider script. DRI3 warnings under Xvfb were nonfatal. |

### Repeat the gate or run just Settings

Run Bash from the repository root as a non-root test user. For Fish, start `bash` before pasting. See the Tools step in [desktop CI](.github/workflows/desktop-layer.yml) for GTK 3/4, Adwaita, PyGObject, Cairo, Xvfb, icons, jq, Lua, fd, ShellCheck and mock application setup. Also use Git, GnuPG, coreutils and Python 3. Signing tests use only generated disposable identities in temporary repositories. Never supply Sean's key.

The following block runs all 34 gate and supplemental commands on the checkout under test. It keeps separate temporary homes and logs. To reproduce a historical result, use a disposable checkout at that exact commit and point `manifest` at the absolute TSV path in this handoff checkout. Use `groups=(rc4-verified)` for rc.4 and `groups=(rc5-gate rc5-supplement)` for rc.5. `phase2-gate` is the current Settings branch baseline (59 update and navigation checks since `6814d3e`). Changing the group alone does not change source revisions.

```bash
(
  set -eu
  umask 022
  manifest="$PWD/docs/audits/phase1-close/tests.tsv"
  groups=(phase2-gate rc5-supplement rc7-supplement)
  logs=$(mktemp -d)
  printf 'Evidence in %s\n' "$logs"
  git rev-parse HEAD
  failed=0
  run_prime_suite() {
    local suite="$1" runner=bash sandbox log rc
    shift
    sandbox=$(mktemp -d "$logs/home.XXXXXXXX")
    log="$logs/${suite##*/}.log"
    if [[ $suite == *.py ]]; then runner=python3; fi
    if env -i PATH=/usr/bin:/bin HOME="$sandbox" XDG_RUNTIME_DIR="$sandbox" \
      USER=test LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 GDK_BACKEND=x11 \
      GSK_RENDERER=cairo GSETTINGS_BACKEND=memory \
      timeout 180 "$runner" "$suite" "$@" >"$log" 2>&1 </dev/null
    then rc=0
    else rc=$?; failed=1
    fi
    printf '%s exit=%s log=%s\n' "$suite" "$rc" "$log"
  }
  for group in "${groups[@]}"; do
    count=0
    while IFS=$'\t' read -r label suite result; do
      [[ $label == "$group" ]] || continue
      run_prime_suite "$suite"
      count=$((count + 1))
    done < "$manifest"
    case $group in rc5-supplement) expected=14 ;; rc7-supplement) expected=3 ;; phase2-gate) expected=42 ;; *) expected=20 ;; esac
    if (( count != expected )); then echo "Incomplete group $group"; failed=1; fi
  done
  exit "$failed"
)
```

For the focused Settings loop, replace the entire `for group … done` section above with the following lines. Keep the enclosing subshell, function and final exit. Check each log for skips and counts. Store only reviewed images in the audit folder.

```bash
  run_prime_suite tests/check-update-ui.sh "$logs/screens"
  for suite in tests/check-{settings-app,settings-wifi,settings-bluetooth,settings-sound,settings-display,settings-notifications,settings-accounts,settings-apps,settings-datetime,lock-clock,settings-region,backup,settings-storage,settings-power,foundation-ui,menus,static,syntax}.sh \
               tests/check-row-text.py \
               tests/check-spotlight-providers.py; do
    run_prime_suite "$suite"
  done
```

### Additional repo suites and machine checks

These complement the recorded gate. Run each command separately in a disposable test environment with the CI fixtures. Capture each exit and resolve failures. The static wrapper runs `check-static.py`. The signing wrapper drives `check-graphical-install.py`. The draft desktop upgrade fixture needs full history including `v2026.10.0`. **That tag is missing here.** Run this fixture in a trusted full-history checkout or record it as blocked. Never fabricate the tag. Its throwaway tags cannot prove the real signed upgrade.

```bash
python3 tools/check-distribution.py . HEAD
bash tools/check-os-release.sh
bash tests/check-desktop-upgrade.sh
(
  set -e
  for suite in tests/check-{timetable,greeting,import,personal-addons,doctor-breakage,ssh,file-history,prime-do,shellcheck,plain-fixes,snap}.sh \
               backends/arch/test-{autoupdate,boot-health,idle,lifecycle,setup}.sh; do
    bash "$suite"
  done
)
bash layer/addons/ai/tests/run.sh
GSETTINGS_BACKEND=memory timeout 20 xvfb-run -a python3 tests/check-setup-window.py
GSETTINGS_BACKEND=memory xvfb-run -a python3 tests/check-welcome.py
xvfb-run -a python3 tests/check-text-size.py prime-control
xvfb-run -a python3 tests/check-text-size.py prime-switch
python3 layer/bin/prime-switch --check
GDK_BACKEND=x11 xvfb-run -a layer/bin/prime-quick-settings --selftest
```

| Environment | Commands and scope |
|---|---|
| Docker, disposable Arch containers | `bash tests/install-in-container.sh` runs install, second-account and uninstall checks. `bash tests/packs-in-container.sh` runs pack checks. `bash backends/arch/test-system-in-container.sh` runs system install checks. Its optional `FULL=1` performs a package update inside the container. Never run those inner install/uninstall helpers on a daily machine. |
| [Installed test desktop](tests/e2e/README.md) | `make check` for structural and contract checks. `bash tests/e2e/run-all.sh --layer journeys` opens windows. `bash tests/e2e/run-all.sh` runs all three. See `tests/e2e/results/<timestamp>/`. Verify which build is installed before attributing results. |
| [Headless Arch guest](tests/vm/README.md) | Use a dedicated prepared guest with QEMU/KVM and the documented seed and disk. In order run `bash tests/vm/start-vm.sh`, `bash tests/vm/provision-vm.sh`, then `make check-vm` (equivalent to `bash tests/vm/run-suite.sh`). Provision only from a clean test copy with no private assets. |
| CachyOS boot harness | With QEMU, OVMF, bsdtar, curl and SSH in a fresh test checkout run `PRIME_VM_GL=0 bash tests/vm/run.sh all` for the accepted 2D path. This runs fetch, base and prime. See `tests/vm/.work/`. The custom stock Calamares, signed upgrade, changed-kernel and physical tests require separate evidence. |
| Public delivery guard | Only for a separately approved release review with a known trusted base, `bash tools/check-beta.sh REPO TRUSTED_STABLE_COMMIT CANDIDATE_TAG` is read-only. No publication is authorized here. |

## Code and evidence map

- **Application** — `layer/bin/prime-system-settings` (GTK4/Libadwaita). Start at `PAGES`, `SIDEBAR_GROUPS`, `ROW_TARGETS`, `DEEP_SETTINGS`, `row_target`, `Settings.focus_target`, `p_*` and `BUILDERS`. Use `layer/bin/prime-settings` for the settings command layer and `layer/lib/prime_tokens.py` for shared design tokens.
- **Routes and desktop** — `layer/applications/prime-settings.desktop`, `layer/default/prime-tools.json`, `layer/default/menu.json`, `layer/default/hypr/prime.lua`, `layer/default/waybar/`, `layer/bin/prime-{spotlight,dock,start,bar,quick-settings,wifi,bluetooth,keyboard}`.
- **Update safety** — `layer/bin/prime-{update,update-policy,snapshots,auth-agent}`, `layer/system/updates/prime-{system-update,recovery}`, `backends/arch/test-system-update.sh`, `tests/check-recovery.py`, `tests/check-touchpad.sh` and `tests/check-update-ui.sh`.
- **Evidence** — [#278 desktop review](docs/audits/phase1-rc2/rc3-desktop-review.png), [Phase 1 screenshots and hashes](docs/audits/phase1-close/SHA256SUMS), [Phase 2 images and hashes](docs/audits/phase2-settings/SHA256SUMS). Verify with `sha256sum -c SHA256SUMS` from each report directory. Local-only VM evidence is under `tests/vm/.work/stock4/evidence/` and `tests/vm/.work/guard-qa/kernel-frozen/evidence/`. Keep raw files local.
- **Next report** — extend `docs/audits/phase2-settings/` with a dated control matrix, screenshots, checksums, build IDs, commands, results, limitations and spend per gate. Mark fixture, VM and physical evidence separately. Never capture passwords, network names, personal files or unrelated windows.
