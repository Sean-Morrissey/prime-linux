# Phase 2 final-audit fix round — plan and handoff

Status: **gate open.** The Codex final audits on signed rc.7 (`94eb754`) are `audit-code-final-2026-12-20.md` (9 blockers) and `audit-visual-final-2026-12-20.md` (premium bar not met, 6 MUST items). This file is the starting point for a fresh session. Follow `HANDOFF-PHASE2.md` rules plus Sean's standing model and spend rules (Opus 5.5 builds; Sonnet/Haiku subagents for search only; commit per item; no push, sign or release without Sean).

Each fix gets a regression test that fails on rc.7 code. Run that test first to watch it fail.

## A. Code blockers (all required)

| # | Area | Fix direction | Proof |
|---|---|---|---|
| C1 | Backup: rename during a single-copy backup erases the only version (`prime-backup` merge + `--existing` delete pass) | Take one inventory of HOME (rel paths after excludes) **before** staging. Delete from Latest only paths absent from that inventory. After merge, verify that every inventory path exists in Latest. Otherwise leave it unlisted. | check-backup: rename a file between staging and the delete pass; the old or new name must survive, or the backup is not listed. |
| C2 | Backup: os.walk read error publishes an incomplete copy | `os.walk(onerror=raise)`. Any traversal error aborts before listing. Keep `.in-progress`. | Fake an unreadable staged dir; Latest stays unlisted, the next run completes it. |
| C3 | Backup: a failed save re-lists an invalid Latest; cleanup rsync is checked after publish | Record whether Latest was listed before the run and restore exactly that on failure. Check every step's result **before** re-listing. Re-list last. | Fail the merge halfway, then fail the next first flush: Latest is not offered. Fail the third flush and the cleanup rsync: not offered. |
| C4 | Backup: metadata read error during migration wipes history | `complete_list`/`candidates` return three states: absent / ok / unreadable. Unreadable or malformed → stop with a message, never migrate or prune. | An injected listdir error on a legacy drive keeps every dated backup. A malformed list does not expose `.in-progress`. |
| C5 | Security: the old-helper check is bypassed by repair buttons and an empty report | Probe `prime-security version` separately with its own timeout, never from report contents. Gate **every** mutation (Home-only repair, prime-fix paths) on api ≥ 2. Disable those controls up front (visual SHOULD too). | check-settings-security: old helper + keys-only broad rule → repair refused; report timeout + old helper → stale shown. |
| C6 | Security: firewall off with enabled-but-stopped sshd and an empty `is-enabled` | Empty `is-enabled` output means unknown. Firewall off requires the confirmed states inactive and disabled/masked/not-found. | Fake: inactive + empty is-enabled → firewall off refused. |
| C7 | Security: LAN promise vs effective rules | Treat any DENY/REJECT/LIMIT rule ordered before the LAN allows as uncertain. An inactive firewall means `state` can't say home-only. A failed rule-file read means unknown, not "no broad rules". | Fixtures: earlier deny, inactive firewall, unreadable rules → "Can't tell" / not home-only. VM security-drive adds an earlier deny case. |
| C8 | Login: editing the manual username keeps the password | Clear the password on any manual username text change. | check-login-theme: type password, edit name, submit → empty password sent. |
| C9 | install-system: an interrupted save is trusted on retry; restore errors are swallowed | Save to `dst.prime-tmp`, cmp, then mv. A save with no matching original counts as missing. Restore failures exit non-zero with a message. | check-system-files: truncated save → retry re-saves from the original; failed restore → non-zero. Fix the chained `&&` asserts (lines 30, 33, 41). |
| C10 | Sound / Undo announce early (medium) | Test sound: "Playing…" only after paplay exits 0. Show neutral progress until then. Undo: check prime-theme `--apply` / reload results, and name a live-apply failure. | The 1 s failure stub gives only "Couldn't play". A failed reload is named in the Undo toast. |
| C11 | Welcome retained permission (medium) | Re-read the autonomy level on Skip. If the query fails, show "unknown" and leave the setting unchanged. | check-welcome: the level changes during Welcome → summary shows the new value; query fails → no "Always ask" claim. |

Also strengthen the PARTIAL tests the audit named (sound 1 s stub assertion, N6 mismatched readback, two consecutive failures).

## B. Visual MUST items (all required)

| # | Fix (default chosen; Sean can override in BACKLOG) |
|---|---|
| V2 Everyday apps | Welcome says "Saves your preference — Settings › Apps can add a browser and email app." Don't claim installs. |
| V3 Completion | "Setting things up…" until every result lands, then "You're all set" or "Setup didn't finish". Separate icons for installing, unavailable and failed. Short labels that fit without truncation. |
| V4 Encryption | Remove "gives nobody your files" and "fine at home". Keep the backup warning. One forward action (Continue). Same wording on Security's disk row. |
| V5 Welcome frames | Verify one continuous first run in a clean VM. Welcome stays frameless throughout (titlebar rule applied before Welcome maps). |
| V6 Assistant permission | **D56 default:** keep the step, but replace the slider with three selectable rows, each with a one-line scope. Default is Always ask. Add the note "Applies once an assistant is set up". (The alternative, moving it into assistant setup, is Sean's call.) |
| V7 Camera recording | Camera › Record uses the Sound page's microphone check and is hidden without a mic. Success only after the recorder exits 0 and the file is non-empty. |

## C. Visual SHOULD items to do (cheap, user-facing)

Security controls disabled during an unfinished update. "Get a file back" only when File History is available. Updates wording: "Checking won't install updates" and "Check for updates". Security headline leads with a recommendation when one exists, and counts only passed checks. Login: edge arrows when the account list overflows. Sound: trim the duplicated subtitles.

**Deferred** (scope cut, logged in BACKLOG): navigation icons (16), grouping identical GPUs (19), merging the Processor, Graphics and Gaming pages (20), the Welcome wallpaper second row (13), moving backup-format jargon into help (14), the Home heading (15), sidebar scroll rounding.

## D. Then the gate again

1. Full gate run (`HANDOFF-PHASE2.md` test record) plus the new tests. Visual check of every changed row in VM screenshots.
2. **Sean decides history first** (see below), then signs rc.8.
3. VM: rc.7 → rc.8 upgrade, plus a fresh rc.8 install with a full first run (V5).
4. ProBook and desktop rc.8 upgrades, only with Sean's OK.
5. Codex audit (Sean runs it in his terminal from a committed request), then Fable 5.2 for the final gate only if Sean agrees.
6. Report to Sean and ask for /cost.

## Open decision for Sean: published history

The withdrawn desktop screenshot (`docs/audits/phase1-rc2/rc3-desktop-review.png`, added in `d889a32`) is still in the branch history, under signed tags rc.6 and rc.7. A pull request would publish it. Options:

- (a) accept it;
- (b) rewrite the branch to drop it before signing rc.8 — the rc.6/rc.7 tags stay local only;
- (c) open the PR from one squashed commit.

Recommended default: **(b)**, done right before rc.8 is signed so nothing is signed twice. GitHub `main` (`651302a`) gained only 3 README commits since v2026.12.1, and a test merge shows no conflicts.
