# Phase 2 · Task 14 · Accessibility

19 December 2026 (Detroit) · `settings/phase-2` after `9f625b5` · Claude Code (Opus 5.5)

## What changed

**Bugs fixed:**
- **Pointer size did nothing.** Settings saved the size into the theme, but nothing read it.
  Sign-in set the pointer with a fixed 24 (`hyprctl setcursor … 24`, `XCURSOR_SIZE,24`). Now the
  chosen size is applied in three places:
  - at once, through `hyprctl setcursor`;
  - for GTK apps, through gsettings `cursor-size`;
  - for apps opened afterwards, through Hyprland's `env`.

  Sign-in uses `$prime_cursor_size` (`env.conf`, `autostart.conf`, with a default in
  `prime.conf`).
- **Reset rebuilt the theme from the old settings.** The theme commands ran before the cleared
  settings were saved. So after Reset on this page, the pointer stayed large and Reduce motion
  stayed on. The same was true of Appearance's Reset and of Reset everything. Now the settings are
  saved first and the theme is rebuilt from them.
- **The magnifier row gave the wrong keys** ("Super and =", but the keys are Super+Alt+=). It is
  now a real **Zoom** control: −, the level and +, from 100% to 500%. The row gives the right keys,
  including Super+Alt+0 to undo.
- **High contrast left the focused window's border 40% transparent.** It is now solid, and 2 px
  thick. The bar's reload no longer puts the faint border back.
- **Tab in the sidebar walked through every section**: 13 presses from Accessibility to its first
  control. Now Tab goes from the sidebar to the page, Shift+Tab goes back to Find a setting, and
  the arrows still move within the sidebar (D36).

**The page:**
- **Reset** now covers text size and zoom too. It never turns off the screen reader (D33), and its
  row says so.
- **Screen reader:** when Orca isn't installed, the row says that turning it on installs it first.
- **Pointer size:** a size you chose stays when high contrast is turned on (D34).

## Evidence

| Kind | What was proven |
|---|---|
| **Fixture GUI** (`tests/check-settings-accessibility.sh`, 21 checks) | Real Settings in Xvfb. Effects are read back where the desktop reads them: gsettings (keyfile), GTK's settings.ini, the theme Hyprland sources, and the Hyprland block. **Text size** Larger gives Inter 13 instead of 10, and goes back. **Pointer size** 40 reaches the theme and gsettings, and sign-in reads the variable. **High contrast** on and off. **Reduce motion** turns Hyprland's animations and blur off and GTK's animations off, then back on. **Zoom** goes to 150%, stops at 500% and returns to 100%. **Screen reader:** the real `prime-screen-reader` starts and stops a stand-in Orca, and the setting apps watch follows. **Reset** brings everything back except the screen reader. **Over AT-SPI (what Orca reads), all 332 controls on the 26 pages have a name.** **Real Tab presses:** one Tab from the sidebar reaches Screen reader, then each control once, top to bottom: Screen reader → High contrast → Text size → Pointer size → Reduce motion → Zoom → Zoom out → Zoom in. Shift+Tab goes back to search, and Down moves within the sidebar. Without Orca it reports "missing", and the row says so. |
| **Real Hyprland 0.57** (`tests/vm/accessibility/hyprland.sh`, Prime on CachyOS in a disposable VM, **38/38**) | Changes go through the toolbox inside the signed-in session. **The pointer is measured on screen**, from two frames of the guest's display: 20 px tall, **34 px at Extra large, at once**, and 20 again after Reset. Apps opened afterwards get XCURSOR_SIZE=40. **After signing out and in, it is still large (30 px) with XCURSOR_SIZE=40.** **Text size Larger:** GTK font Inter 10 → 13, and **the bar's clock text measured 8 → 11 px**, then back. **High contrast:** Hyprland's focused border went from 66… to ff… (solid), and 1 → 2 px, then back. **Reduce motion:** Hyprland's `animations:enabled` and `blur:enabled` false, then true again. **Zoom pressed on the keyboard:** Super+Alt+= gave 150% and then 200%, Super+Alt+- gave 150%, and Super+Alt+0 gave 100% (`cursor:zoom_factor`). **Screen reader:** Orca running, apps told, and speech-dispatcher started for it. **Super+Alt+Escape turned it off and on again.** Reset left it on. [Zoom at 200%](accessibility-vm-zoom.png), [pointer at 40](accessibility-vm-pointer.png). |
| **Regression** | Full `phase2-gate` **36/36**. check-tokens, check-hypr-lua, check-static, check-touchpad, check-waybar-updates, check-greeting, check-settings-app and check-first-session also pass after the theme changes. ShellCheck is clean on every new and changed script. |

Screenshots (made-up data): [page](accessibility-page.png), [high contrast](accessibility-high-contrast.png).

**Two lessons from the VM.**
- The first run said "the bar doesn't grow". The bar keeps its height, but its text does grow, so
  the check now measures the text.
- "Reduce motion did nothing" was the test's own helper: jq's `//` drops a `false`. Both fixed in
  the test, and the product was right.

**Also fixed: `check-lock-clock.sh`.** It failed every day between 10:00 and 12:59, because
24-hour and 12-hour clocks print the same digits then ("10:35"). Its lock screens now run in a
time zone where it is 3 pm. That fits the earlier failures at the keyboard gate.

**Test speed.** The labels sweep first took 3.8 min. AT-SPI's thousands of calls into the app each
waited up to 5 ms for the test's sleep-based main loop. A blocking loop with a 10 ms heartbeat, a
focus-event listener and one long-lived walker bring the whole suite to about 48 s.

## Not done here, on purpose

- Sticky/slow keys, colour filters, a persistent zoom level, a focus-follows-reader zoom: Phase 8
  (deep accessibility, scope cut).
- Hearing Orca's speech and a real person's Tab walk: checklist section L.
