# Phase 1 · Updates controls

18 December 2026 · All 34 checks in [check-update-ui.sh](../../../tests/check-update-ui.sh) passed in Xvfb with a disposable home and isolated state. The [five screenshots](SHA256SUMS) use fictional packages and snapshots.

| Area | Checks | Evidence |
| --- | ---: | --- |
| Entry points | 3 | Verified the dock's initial pinned Settings desktop entry and Start command, loaded that Settings executable and activated the Updates card and sidebar row. |
| Settings search | 8 | [Search result and schedule](schedule.png). Update schedule, Undo the last update, Recovery, System snapshots, Community apps, AUR, What's waiting and Pause automatic updates each opened Updates. |
| Policy | 4 | The four options saved through the actual policy helper and service in test mode. Settings read back each selection and its description. |
| Schedule and pause | 6 | Saved 23:00–04:00, rejected identical hours, declined two authorizations, confirmed a seven-day deadline and resumed. |
| Now | 4 | Activated Update everything, What's waiting, Undo the last update and System snapshots. Verified each program and argument at dispatch. |
| Unavailable service and recovery holds | 5 | An absent service offered setup. Both the new service and a simulated previous JSON response distinguished repair and trial holds from a user pause. Settings refreshed after the hold ended. |
| Panel actions | 4 | [Community update list](whats-waiting.png), [snapshot list](system-snapshots.png), [Try once](undo-an-update.png) and [Keep this system](trial-system.png). Checked the commands behind the visible result buttons. |

## Changes covered

- `layer/bin/prime-system-settings` expands search terms, reads back schedule and policy after an authorization attempt, blocks identical hours and refreshes the page when recovery state changes while another window is open.
- `layer/bin/prime-update-policy` describes scheduled and security-triggered updates.
- `layer/system/updates/prime-system-update` distinguishes required repair and trial recovery in the status JSON. Settings also understands the earlier service using the existing state files.
- `tests/check-update-ui.sh` covers the controls above. Run `bash tests/check-update-ui.sh` from the checkout. An optional output directory saves new captures.

## Limits

The test activates GTK signals and inspects command dispatch. It substitutes the dock renderer, authorization, package providers, snapshot metadata and boot state. No live transaction or reboot occurred. The older response test removes the new field from the real service's test output. Captures use a test window title and omit launch subtitles on the result panels. The signed hardware run has [separate evidence](../phase1-signed/probook.md). Live pointer input, installing community software, a real authorization dialog and a new signed build require separate verification.
