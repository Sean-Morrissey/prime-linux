# Phase 2 Settings · backlog and deferred checks

Items accepted for later. Not blocking the Phase 2 gate unless marked otherwise.

## Design

- **Bar quick panels (after Phase 2).** Sean noted on 18 Dec 2026 that the bar's Wi-Fi icon (and now the Bluetooth icon) opening the full Settings window is clunky next to a Mac-style quick pop-up. Wanted: a small panel from the bar with the on/off switch, nearby or paired items and one-click connect, plus "Wi-Fi settings…" / "Bluetooth settings…" for everything else. It is accepted as-is for Phase 2.
- **Undecided launchers** (from the [control inventory](controls-2026-12-18.md)), to be settled later: App Store (`gnome-software`, storefront is Phase 5), "Edit the window & keyboard settings file" (`gnome-text-editor`) and "Open the notification centre" (`swaync-client`).
- **Blueman package.** Settings no longer opens Blueman, but `blueman` is still in `os/arch/packages.txt` and the ISO list. Its tray applet may be the default pairing agent for incoming requests. Removing it, and whether Settings should become the default agent, is a separate decision.

## Clean-up

- **Apostrophes show as `&apos;` in row subtitles.** The shared `choice()` helper (and others) escape text with `GLib.markup_escape_text` and then set `use_markup=False`, so the escape is rendered literally. Visible wherever a subtitle contains an apostrophe, for example Sound's "the screen&apos;s speakers". Found during task 4; pre-existing, not introduced by Phase 2. The fix is to stop escaping where markup is already off, which touches a helper used by most pages, so it wants its own change with a full regression run.

- **ShellCheck 0.12:** 23 warnings in 11 files that predate Phase 2. The worst is `layer/system/updates/prime-system-update` with 8. Twelve come from the checks new in 0.12 (SC2336/SC2337). `tests/check-shellcheck.sh` fails until they are fixed or justified.

## Deferred hardware checks

### ProBook Wi-Fi (when unpacked, non-blocking)

Run Settings from the branch under test on the ProBook, on Sean's network.

1. Wi-Fi & Network lists nearby networks, with the home network first once connected.
2. Forget the home network. Join it with a deliberately wrong password: "didn't accept" appears within about 5 s and the dialog stays open.
3. Retype the right password. It connects, and the page shows the network and an address.
4. Disconnect, then Connect: no password asked.
5. Hotspot on. A phone joins it using the name and password shown, and loads a page. Hotspot off: back on the home network.
6. Reboot: it rejoins by itself.
7. Press the Wi-Fi hardware key (if fitted). The page explains it, without a dead switch. Press it again to restore.
8. The bar's network icon opens Settings at Wi-Fi & Network.

### Bluetooth with a real device (Sean present, scheduled 19 Dec 2026, non-blocking)

Deferred by Sean to a session with him present. Follow the steps in the [Bluetooth report](bluetooth-2026-12-18.md#real-device-run-needs-sean). The existing paired device on the desktop is left untouched throughout.

**After it passes:** remove `blueman` from `os/arch/packages.txt` and `os/cachyos/archiso/packages_prime.x86_64`, plus its window rule in `layer/default/hypr/windows.conf`, so Settings is the only pairing agent. Then decide whether Settings registers as the default agent so incoming requests reach it. Blueman stays installed until then.
