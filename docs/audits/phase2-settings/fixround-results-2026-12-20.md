# Phase 2 final-audit fix round — results

20 December 2026 · branch `settings/phase-2` · Claude Code (Opus 5.5). Plan: [fixround-plan-2026-12-20.md](fixround-plan-2026-12-20.md). Audits: [code](audit-code-final-2026-12-20.md), [visual](audit-visual-final-2026-12-20.md).

Every fix has a regression test, and every new test was first run against the rc.7 code (`v2026.12.2-rc.7`, worktree or soft-assert copy) and seen to fail there. Local commits only: nothing pushed, signed or released.

## Code blockers

| # | Fix | Test (fails on rc.7) |
|---|---|---|
| C1 | Single-copy backups take one inventory of HOME (`rsync --list-only`, same exclusions) before staging. Only paths missing from it are cleared from Latest (in Python, every error checked). Before Latest is listed, every inventoried file still in HOME must be in it. | check-backup: a file renamed after staging keeps its saved version |
| C2 | `os.walk(onerror=raise)` while moving into Latest. A failure leaves it unlisted, and `.in-progress` is kept. | an injected scandir error on a staged folder → not offered; the next run completes it |
| C3 | Latest's listing from before the run is restored exactly after an early failure. Cleanup and verification come before listing, and listing is last. A failed final flush unlists it again. | merge fails halfway, then the first flush fails → not offered; third flush fails → not offered; deleting a removed file fails → not offered |
| C4 | `complete_list` returns absent/ok/bad, and `candidates` raises on a read error. A bad list or folder read stops before migrating or pruning. `list` offers nothing then. | listdir error on a legacy drive → every dated backup kept; damaged list → nothing unfinished offered, nothing let go |
| C5 | Settings probes the installed helper's api on its own, so a timed-out report no longer hides a stale helper. The helper repairs (firewall, ssh-off, ssh-lan) are disabled while it is stale, and `prime-fix` refuses them below api 2. | old helper + keys-only broad rule → button disabled, prime-fix refuses; report timeout → still "Finish installing the update" |
| C6 | Empty `is-enabled` means unknown. Off requires inactive/failed **and** disabled/masked/not-found for both units. | enabled-but-stopped sshd with an unanswered is-enabled → firewall off refused |
| C7 | `ssh_reach`: a deny/reject/limit rule before the home-network allows, a firewall that isn't running (ufw.service, plus `ufw status` as root) or unreadable rule files mean "can't tell", never home-only. `apply` now also starts ufw.service. | earlier deny, earlier limit, stopped firewall, unreadable user6.rules → not home-only; ssh on refused |
| C8 | Editing the typed username clears the password. | check-login-theme: type password, edit name, submit → empty password |
| C9 | Kept copies go to `<saved>.prime-tmp`, are compared, then renamed. A kept copy that doesn't match a not-yet-replaced original is made again. Uninstall checks each restore and exits non-zero with a message. The chained `&&` asserts are split. | truncated kept copy → re-saved from the original; restore that can't happen → non-zero, copy kept |
| C10 | Test sound: the button shows a neutral "Testing…", and "Test sound played" appears only after paplay exits 0. Undo checks `prime-theme --apply` and the Hyprland reload, and names a failed live apply. | 1 s failure stub → only "Couldn't play"; failed --apply / reload named |
| C11 | `current_autonomy()` is None when it can't be read, and Skip re-reads it in the apply thread. An unreadable level shows "Couldn't check it" and stays unchanged. | level changed during Welcome → summary shows it; failed query → no "Always ask" |

PARTIAL coverage named by the audit, now covered: the 1 s sound stub (both callbacks checked), N6 (a drive id that reads back differently fails Choose), two consecutive failures and a corrupt record (C3/C4).

## Visual MUST

| # | Change | Test |
|---|---|---|
| V2 | Everyday use: "Saves your preference — Settings › Apps can add a browser and email app". The step no longer says Prime adds the apps. | check-welcome |
| V3 | "Setting things up…" until every result is in, including packs that install in their own window (results file plus window watch). Then "You're all set", "A few things need a look" or "Setup didn't finish". Separate icons for installing, coming soon, failed and unknown. Short values sit beside the row and anything longer goes underneath in full. | check-welcome |
| V4 | No "gives nobody your files" and no "fine at home". The backup warning stays, the step has only Continue, and Security's disk row uses the same wording. | check-welcome |
| V5 | Hyprland 0.57+: `prime.lua` adds hyprbars' `no_bar` rule for Welcome once the plugin is loaded (re-read on prime-titlebars' reload), never before, so there is no login config error. | check-hypr-lua. **Not yet proven on a real first run** (VM step after rc.8 signing). Hyprland <0.57 native config is unchanged. |
| V6 | D56 default: three selectable rows with a one-line scope each, and "Applies once an assistant is set up". The current level is preselected; nothing is preselected if it is unknown. | check-welcome |
| V7 | Camera › Record uses Sound's `microphones()` check (Dummy stand-ins excluded) and is hidden without a microphone. Success requires that the recorder was still recording at 5 s, ended when stopped and left more than a WAV header, and that pw-play succeeded. (pw-cat exits 1 on SIGINT here, so "exit 0" can't be the test for a recording Settings stops itself.) | check-settings-devices: empty recording, failing recorder, no microphone |

## Visual SHOULD done

Security controls disabled up front during an unfinished update. "Get a file back" only when File History is available, otherwise "Back up your files". Updates: "Checking won't install updates" / "Check for updates". Security's card is amber and leads with the recommendation, counting only passed checks. Login: edge arrows when the accounts overflow, one whole account at a time. Sound: the descriptions repeating their rows are gone, and the Advanced mixer line is shorter.

Deferred as planned: navigation icons (16), grouping identical GPUs (19), merging Processor/Graphics/Gaming (20), Welcome wallpaper second row (13), backup-format jargon (14), Home heading (15), sidebar scroll rounding.

## Fixtures brought in line with the new contract

`backends/arch/test-system-update.sh` §18 and `tests/check-ssh.sh` modelled an enabled firewall without a running ufw.service, without user6.rules and with a fake ufw that had no `status`. Real CachyOS (checked on the desktop: enabled, active, both rule files 644) has all three. The fixtures now do too.

## Gate

Tested commit `6a336b2` (before the D57 rewrite; the rewrite changes no file but the withdrawn image), this desktop, a separate temporary home for each suite, as in `HANDOFF-PHASE2.md`.

| Run | Result |
|---|---|
| Gate groups phase2-gate (42) + rc5-supplement (14) + rc7-supplement (3) | 59 commands, all exit 0; 1302 counted passes |
| Additional repo suites | 23 of 26 commands exit 0, including check-welcome.py |
| `tests/check-shellcheck.sh` | fails as on rc.7: 24 warnings, the same set as rc.7 (BACKLOG clean-up); the one this round added was fixed |
| `tests/check-desktop-upgrade.sh` | blocked: tag `v2026.10.0` is missing in this checkout (as recorded in the handoff; not fabricated) |
| Containers, VM, physical machines | not run in this round; the VM steps follow rc.8 signing (plan §D.3) |

The first gate run caught two fixtures (test-system-update §18, check-ssh) and the additional suites caught three follow-ups (prime-fix in dry runs, check-timetable wording, an SC2337 warning). All of them are fixed in `47e2f55`, `e49d951` and `6a336b2`.

## Not proven here

- V5 on a real first login (needs the signed rc.8 VM run). The Lua effect key `hyprbars:no_bar` comes from the hyprbars README.
- Camera Record against real PipeWire with a real microphone (stopping by SIGINT, file contents).
- C7's deny-before-allow case on real ufw (VM security-drive).

## D57: history rewritten (Sean's option b)

`docs/audits/phase1-rc2/rc3-desktop-review.png` (added in the old `d889a32`) was removed from every commit of `settings/phase-2` from that commit on (`git filter-branch --index-filter`, 85 commits, no merges, none signed). The final tree is unchanged, all 416 commits and their messages are kept, and the image is reachable from nowhere on the branch. Commit hashes from `d889a32` on are new, so the hashes quoted in earlier reports name the old history.

| Signed tag (stays local, unchanged) | Its commit | The same commit on the rewritten branch |
|---|---|---|
| `v2026.12.2-rc.6` | `c86c31f` | `c2c0098` (differs only by the image) |
| `v2026.12.2-rc.7` | `94eb754` | `674f647` (differs only by the image) |

The old history is kept outside the repository in a local bundle, under the owner's config backups. The local `foundation/phase-1` branch still holds the old commit; it is not part of the pull request. rc.8 gets signed on the rewritten branch, so nothing is signed twice.

## Spend

Sean's `/cost` for this fix-round session: **$13.60** (Opus 5.5 $13.60, Haiku 4.5 under $0.01; wall clock 8 h 5 m, API 30 m 43 s). Running total **$198.91**, up from $185.31. The round's cap was $60, with a hard stop at $250.

Sean's `/cost` after the rc.8 VM gate, the laptop and desktop upgrades, and the D59 fix and rc.9 rollout: **$23.10** for the whole session (Opus 5.5 $23.09, Haiku 4.5 under $0.01; wall clock 9 h 15 m, API 50 m 39 s). That is $9.50 since the $13.60 recorded above, for a running total of **$208.41**. Sean's decision: Fable 5.2 is the only auditor, with no Codex.

Sean's `/cost` after the Fable audits, rc.10 and rc.11 fix rounds, the rc.10 rollout and the final v2026.12.2 signing: **$49.83** for the whole session (Opus 5.5 $42.18, Fable 5.2 $7.65, Haiku 4.5 under $0.01). That is **$26.73** since the last note, bringing the running total to **$235.14**.

Sean's `/cost` during the PR #22 check fixes: **$59.14** for the whole session (Opus 5.5 $51.49, Fable 5.2 $7.65, Haiku 4.5 under $0.01). That is **$9.31** since the last note, bringing the running total to **$244.45**. AWS credit remaining before this round, per Sean: $597.71.
