# ProBook 450 G3 | Supervised hardware verification

18 December 2026, Detroit time. The owner confirmed saved work, AC, an independent backup, rescue access and use of the external mouse. This machine has Intel HD 520 graphics with i915, Wireless 8260 with iwlwifi and kernel 7.3.9-1-cachyos. Ethernet was disconnected. No physical desktop screenshots were collected.

## Upgrade

1. Verified clean signed v2026.12.0 on stable. Root snapshot #51 at 14:11 was read-only, with matching filesystem configuration and an installed updater. A separate complete Git bundle preserved the earlier Prime release, since home is separate.
2. Verified the private bundle checksum, tag object, ancestor relationship and [exact candidate](README.md) with installed trust. The existing counter showed 106 and the local database showed zero. A fresh isolated check found 15. The graphical Update everything run used a per-process mirror and applied all 15. Snapshot #52 at 14:13 contained the new recovery helpers and the earlier packages. The system reported success, zero failures and no pending migrations.
3. The panel incorrectly warned that community apps could not be checked. AUR HTTP returned 200, pacman listed zero foreign packages and paru -Qua returned 1 with no output or diagnostics. This remains a defect in the signed revision. No community package was installed.
4. The desktop refresh retained the earlier boot. A separate approved restart produced a new boot at 14:17:40. NetworkManager reached full connectivity after 13.52 seconds. A fresh HTTPS request returned 200. Verified the signed revision, clean checkout, matching helpers, timer, title bars, bar, dock, 114 bindings and zero configuration errors. No failed system or user services were observed.

## Lock and power

The user confirmed a concealed desktop, password requirement and same-session return for the power-menu lock. Hyprlock appeared and exited while Hyprland stayed running. The logind LockedHint flag read no during the visible lock, which needs follow-up.

| Cycle | Deep sleep entry → exit | Full network after exit | Lock evidence |
| --- | --- | ---: | --- |
| 1 | 14:20:00 → 14:20:17 | 4.10 s | User saw prompt, Hyprlock running, user confirmed unlock |
| 2 | 14:21:02 → 14:21:21 | 4.04 s | User saw prompt, Hyprlock running, user confirmed unlock |
| 3 | 14:22:02 → 14:22:26 | 3.97 s | User confirmed prompt and password entry before remote inspection |

The kernel recorded three successful suspends and zero failed attempts. All three retained the same Hyprland process, active shell services, title bars and Wi-Fi with fresh HTTP 200 responses. Timing uses kernel suspend exit to NetworkManager CONNECTED_GLOBAL. The prior touchpad assertion and Safe Mode logout failure remain unresolved. Tap-to-click stayed enabled.

## One-boot rollback

The owner verified #52 at 14:13 in Settings and confirmed Try once. The single-use firmware selection matched the recovery receipt and generated entry. The original loader default remained in place. The approved restart booted a separate trial root at 14:25:46. Full connectivity returned in 13.00 seconds with an HTTP 200 result. The one-shot setting cleared. The original entry was the fallback.

The new root mounted its own snapshot store and shared the existing home volume. The owner confirmed the desktop and usual files were present. Prime remained at signed 8d9bfb6. libzip returned from 1.12.1-1.1 to 1.11.4-2.1 and xorg-server from 26.1.0-4.1 to 21.1.26-1.1. The package database passed its check. The session target was still starting on the first reading and active on recheck. Automatic updates were paused. The snapshot contained historic status for #37, while the recovery screen correctly offered Keep this system.

## Keep and forward recovery

The owner chose Keep this system. Firmware recorded the new default, the one-time setting was absent and Prime resumed automatic scheduling with a new recovery baseline #1. The original root and boot entry remained. The older package versions persisted through a boot at 14:28:18. Wi-Fi reached full connectivity after 13.27 seconds. The active boot entry matched the saved default and the new history was mounted.

An isolated package refresh exactly matched the original 15 package names and version pairs. The owner approved another graphical update through the same private source. At 14:29, snapshot #2 in the new history preserved all 15 previous versions. All 15 live packages then matched the newer targets. The package consistency check, migration check, signature and trial review of #2 passed. Both the panel query and bar query returned status 1 with zero bytes on this machine with no foreign packages.

## Final reboot verified

The kept system booted at 14:32:42. Wi-Fi reached full connectivity in 13.595 seconds and a fresh HTTPS request returned 200. The owner confirmed a normal desktop, usual files, title bars, top bar, dock and no banner. A second check after login found the session target, top bar and dock active, hyprbars enabled and loaded, 114 bindings, zero configuration errors and Safe Mode off.

The installed release passed signature verification at 8d9bfb6. All 15 running package versions matched their newer targets and all 15 in snapshot #2 matched their earlier versions. The package database was consistent. Snapshot #2 qualified for another trial. The timer was active with no pause, pending migration, recovery trial or repair marker. No further restart was requested. The rollback exercised system packages with matching boot files. Prime code in the shared home stayed on the candidate throughout.

## Why the panel took 1 minute 49 seconds

| Local time | Observation |
| --- | --- |
| 14:29:22 | Updater started |
| 14:29:23 | Snapshot and package work underway |
| 14:29:41 | Package work finished |
| 14:29:43 | Forced title-bar rebuild logged |
| 14:30:57 | Last write to the plugin build log |
| 14:31:00 | Desktop services active |
| 14:31:11 | Panel scope closed |

About 19 seconds elapsed through package completion. The forced rebuild and last build log write were 74 seconds apart. That interval suggests the largest delay. It does not measure CPU time or predict exact savings. The total includes time before the panel closed. The installed candidate still forces a rebuild and displays the community warning. The [local follow-up](README.md) requires a signed retest.
