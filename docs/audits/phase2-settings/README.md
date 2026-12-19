# Phase 2 · Settings navigation

19 December 2026 UTC · Development branch settings/phase-2

**Started.** The existing app now puts Home above five [sidebar groups](grouped.png). Typing a recognized setting and pressing Enter, or selecting its page in the filtered list, opens the page, [highlights the matching row](schedule.png) and moves keyboard focus there. A button stays unpressed until the user activates it. Clearing the query clears the highlight.

There are 26 pages including Home. The first index includes 53 named rows on 15 pages. Queries for unavailable controls show a message. Each registered title and alias was checked against the page index. The virtual display test verified focus on fifteen actual row targets including switches, selection menus, sliders and action buttons. The screenshots use fixture data. Live network names and account names stay out of the search index.

The final runs passed 59 update and navigation checks, 36 Settings checks and 262 syntax checks. The initial navigation build also passed 15 foundation UI, 18 menu and 40 static checks plus the Spotlight provider script. DRI3 warnings came from the virtual display.

Changed layer/bin/prime-system-settings and tests/check-update-ui.sh. The signed Phase 1 candidates contain no Phase 2 changes. No live installation was made.

Control inventory: [controls-2026-12-18.md](controls-2026-12-18.md) (238 controls, gaps by category). Wi-Fi in Settings: [wifi-2026-12-18.md](wifi-2026-12-18.md). Bluetooth: [bluetooth-2026-12-18.md](bluetooth-2026-12-18.md). Sound: [sound-2026-12-19.md](sound-2026-12-19.md). Displays: [display-2026-12-18.md](display-2026-12-18.md). Notifications: [notifications-2026-12-19.md](notifications-2026-12-19.md). Users & Accounts: [accounts-2026-12-19.md](accounts-2026-12-19.md). Apps: [apps-2026-12-19.md](apps-2026-12-19.md). Date & Time: [datetime-2026-12-19.md](datetime-2026-12-19.md). Language & Region: [region-2026-12-19.md](region-2026-12-19.md). Storage & Backup: [storage-2026-12-19.md](storage-2026-12-19.md). Power & Battery: [power-2026-12-19.md](power-2026-12-19.md). Keyboard: [keyboard-2026-12-19.md](keyboard-2026-12-19.md). Accessibility: [accessibility-2026-12-19.md](accessibility-2026-12-19.md). Deferred items: [BACKLOG.md](BACKLOG.md). Next, cover the remaining page controls and verify actual actions and error paths, continuing with Top Bar & clock. Network, Bluetooth pairing, sound, displays, notifications, users, apps, date & time, language, storage & backup, power, keyboard and accessibility are done. Everything that needs a person is in one checklist in [BACKLOG.md](BACKLOG.md). The complete physical and clean-install button audit remains open.

Before continuing, read ~/.local/state/prime/phase1-overnight/result.json if it exists. STOP means the desktop reported a failed or broken automatic update. Pause Phase 2 and report it. No result means the observation remains pending and work can proceed.
