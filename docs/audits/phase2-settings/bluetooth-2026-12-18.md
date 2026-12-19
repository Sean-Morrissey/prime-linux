# Phase 2 · Task 3 · Bluetooth

18–19 December 2026 (Detroit) · `settings/phase-2` after `db507d9` · Claude Code (Opus 5.5)

## What changed

Settings › Bluetooth now talks to BlueZ over D-Bus instead of reading `bluetoothctl` output, and pairing happens inside Settings. Blueman and the Rofi picker are no longer used for any Bluetooth task.

- **Bluetooth switch.** It counts only once BlueZ reports the new power state.
- **Adapter states:**
  - Blocked by a key or switch (rfkill `off-blocked`): explained, with no switch shown.
  - No adapter: explained.
  - Service not running: explained, with **Turn on…**, which runs the fixed repair `prime-fix bluetooth` (`systemctl enable --now bluetooth.service`, password in a Prime window).
- **My devices** lists paired devices with their kind (Headphones, Mouse, Keyboard…) and whether they are connected. Connect and Disconnect are checked against BlueZ. **Forget…** asks first, then removes the device.
- **Nearby devices.** **Look for devices** looks for 30 seconds and lists named devices, strongest signal first, with **Stop**. Looking stops when you leave the page and when pairing starts. Devices with no name are not listed.
- **Pairing dialog.** Settings registers its own BlueZ agent (`KeyboardDisplay`) for the device it is pairing. The device's questions appear in the dialog:
  - A code to compare, with It matches / It doesn't match.
  - A passkey to type on a keyboard.
  - A PIN to enter.

  After pairing, the device is trusted and connected, and the dialog reports what happened.
  - A refusal, a timeout or a mismatched code: the dialog stays open, explains, and offers Close.
  - Cancel, Escape and the close button all cancel pairing in BlueZ, and say no to any open question.
  - The agent answers only for the device Settings is pairing, and is unregistered when Settings closes.
- **Search.** "Look for devices" is an exact target, with the aliases pair, pair a device, add a device, scan for devices, headphones and speaker.
- **Bar.** `prime-bluetooth`, behind the bar icon, now opens Settings at Bluetooth, and `prime-bluetooth toggle` is kept for quick settings. The bar's "Bluetooth settings" item (`layer/default/elements.json`) also opens Settings instead of `blueman-manager`.

**Files changed:**
- `layer/bin/prime-system-settings`, `layer/bin/prime-bluetooth`, `layer/bin/prime-fix` and `layer/default/elements.json`.
- New tests: `tests/check-settings-bluetooth.sh` and `tests/fake-bluez.py`.
- Test registration: `.github/workflows/desktop-layer.yml`, `HANDOFF-PHASE2.md` and `docs/audits/phase1-close/tests.tsv`.
- `tests/check-settings-wifi.sh`: fixture state is now written atomically, which fixes a race found in the gate run.
- This report, [BACKLOG.md](BACKLOG.md) and five screenshots.

## Evidence

| Kind | What was proven |
|---|---|
| **Fixture GUI** (`tests/check-settings-bluetooth.sh`, 22 checks, 4 of 4 repeat runs passed) | The real Settings window ran in Xvfb against `tests/fake-bluez.py`, a stand-in bluetoothd on a private session bus. It keeps BlueZ-style state and calls Settings' agent the way bluetoothd does. **Devices:** paired device listed; disconnect and reconnect confirmed by BlueZ. **Looking:** named devices listed by signal, Stop offered, looking stops when you leave the page. **Pairing:** confirm-code pairing paired, trusted, connected and moved to My devices; a keyboard shown its passkey; a speaker PIN sent. **Failures:** refused, timeout and "It doesn't match" explained and not paired; Cancel and window close send CancelPairing. **Forget:** declined, then confirmed. **Radio and service:** power off; rfkill-blocked; no adapter; service stopped, with Turn on… running `prime-fix bluetooth`. **Search:** two queries focus without starting anything. **Agent:** unregistered on close. |
| **This desktop, read-only** | Through the new code against the real system BlueZ 5.88: service reachable, adapter on, one paired device recognised. No agent was registered, nothing was looked for or changed, and no device names were recorded. |
| **Regression** | The full gate (`phase2-gate` 22 commands and `rc5-supplement` 14) passed apart from a fixture race in the Wi-Fi test. That race is now fixed, and 5 of 5 reruns passed. Also passed: update UI 59, Settings 36, Bluetooth 22, Wi-Fi 28, syntax 269 files, `check-plain-fixes`, and ShellCheck on the new and changed shell files. |

Screenshots use made-up names and documentation addresses: [devices and looking](bluetooth-devices.png), [compare a code](bluetooth-confirm.png), [PIN](bluetooth-pin.png), [refused](bluetooth-refused.png), [service off](bluetooth-service-off.png).

## Real-device run (needs Sean)

There is no simulated Bluetooth radio like `mac80211_hwsim` here: `btvirt` isn't packaged on CachyOS. So this needs a real device, on this desktop, with Sean present. It changes the live Bluetooth state only as listed, and the existing paired device is left alone.

1. Run `layer/bin/prime-system-settings --page bluetooth` from this branch, without installing it.
2. Put a spare device (headphones or a phone) in pairing mode. **Look for devices** finds it.
3. **Pair…**. Confirm the code if the device shows one. Check that the device shows as Connected and that audio or input works.
4. Disconnect, then Connect.
5. **Refused pairing:** on a phone, reject the request. Settings should say "it refused to pair".
6. **Timeout:** start pairing a phone and ignore it. Settings should report that it didn't answer.
7. **Radio off:** Bluetooth off, then on. This briefly disconnects any connected device.
8. Forget the test device.
9. Leave the existing paired device as it was.

## Not yet proven

- Real-device pairing, refusal, timeout and radio off (above).
- Incoming pairing requests started from the device, while Settings is not the default agent. These still go to whichever agent is default, Blueman's applet today (see [BACKLOG](BACKLOG.md)).
- LE Audio and headsets with several profiles beyond Connect.

**Rollback:** `git revert` the Bluetooth commit.

## Spend

| Gate | Amount | Source |
|---|---|---|
| Takeover | $0.57 | Sean's `/cost` |
| Task 1 + Wi-Fi | $4.23 | Sean's `/cost` (running total $4.80) |
| Wi-Fi VM proof + Bluetooth | pending | Sean's `/cost` |
