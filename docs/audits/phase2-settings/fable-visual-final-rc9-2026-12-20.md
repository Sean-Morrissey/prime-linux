# Fable 5.2 final visual audit — signed rc.9 (2026-12-20)

Auditor: Fable 5.2, read-only. Input: 40 screenshots from the disposable rc.8 clean VM running the rc.9 checkout (all 27 Settings pages from `--screenshots`, the Welcome steps and summary, the login screen, the microphone test). The screenshots stay in the ignored VM work folder.

**GATE: FAIL** — one MUST.

| # | Status | Evidence |
|---|---|---|
| V2 Everyday apps | Fixed | Welcome step 3 wording; Apps has "Find a browser" and "Find an email app" |
| V3 Completion | Fixed (success state) | "You're all set" summary with six ticked rows |
| V4 Encryption | Fixed | new wording in Welcome and Security |
| V5 Welcome frames | Fixed | every Welcome step is frameless |
| V6 Assistant permission | Fixed | three rows, Always ask preselected |
| V7 Camera recording | Partly | the pages agree on the microphone; the test's feedback is wrong (finding 1) |

1. **MUST — the microphone test asks for speech only after most of the recording is over.** `background()` queues "Working on it…" before "Recording for 5 seconds — say something…". Toasts show one at a time for 4 s each, so the prompt arrives about 4 s into a 5 s recording. Record stays enabled while the test runs, so a second click starts a second recorder. Fix: the recording prompt first; Record disabled ("Recording…", then "Playing…") until the result.
2. SHOULD — the assistant permission levels have different names in Welcome and Settings, and Settings truncates them.
3. SHOULD — Appearance shows a duplicate "prime-tide" tile next to "Tide" after Welcome.
4. SHOULD — the Welcome summary drops "Everyday use"; the step intro says every pack adds apps.
5. SHOULD — "Ask me first" names both an update setting and an assistant level (goes away with 2).
6. SHOULD — Security says "Remote sign-in" and "Remote login (SSH)" for one thing; "Without it" in the disk row has nothing to refer to.
7. SHOULD — Updates: a non-clickable "Update policy" row with an icon; "span midnight", "Prime layer"; the Undo button opens steps.
8. SHOULD — jargon in single rows (Bluetooth service, 600 ms, 4500 K, Virtual-1, virtio-pci, threads).
9–14. NICE — Printers mentions Wi-Fi on a wired computer; Welcome margins and intro styles; small dim text on the login screen; mixed spelling (Personalization / colour / centre); an unheaded first group on Notifications; check that real installs set the time automatically.

Privacy: nothing identifies a person or network. The VM mirrors the host's processor model on Processor and About; leave those screenshots unpublished or use a generic VM CPU.

To close the gate: fix 1 and capture the microphone test during recording and after playback. 2–4 are recommended in the same round.
