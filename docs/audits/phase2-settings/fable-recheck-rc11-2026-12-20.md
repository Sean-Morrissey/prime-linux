# Fable 5.2 re-check of the rc.11 fixes (2026-12-20)

Scope: only `git diff v2026.12.2-rc.10 v2026.12.2-rc.11 -- layer tests`, the "Fable re-check fixes for rc.11" VM evidence in `gate-2026-12-20.md`, and the screenshots `rc11-mic-back.png` and `rc11-mic-done.png`. Read-only; no suites run (the tests were read, not executed; `bash -n` passes on the four changed shell files; the rc.11 tag signature is good).

**RE-CHECK: PASS.** All five rc.10 findings are fixed. Each has a test that would fail on rc.10, with one partial exception noted under finding 2. No new MUST.

The rc.10 findings:
1. VPN rule with a specific source: fixed. A rule on `tailscale*`, `wg*` or `zt*` is now `vpn:` whatever its source. The new test (`in_tailscale0` from 100.64.0.0/10) would fail on rc.10, where `ssh on` refused.
2. Logged app rule: fixed. `ssh on` now also deletes `allow|limit` × `log|log-all` `OpenSSH`, and ufw's parser accepts that form. The `allow_log … OpenSSH` half of the new test would fail on rc.10. The `limit_log` half would pass on rc.10: that code already worked, so it is new coverage only, not a "failed first" test.
3. Uplink counted as "one connection": fixed. A rule on the interface that carries the default route keeps its real source, so any-source reads as everyone and `ssh on` refuses. The CLI says "for your home network and that one connection" when reach is `one`, and the Settings toast only says "home network only" when `state` reports `ssh=lan`. All three tests (uplink, CLI wording, toast) would fail on rc.10.
4. Mic-test busy guard: fixed. The state lives on the window, and a rebuilt page picks up the busy label and stays insensitive. The test would fail on rc.10. The screenshots match: "Playing…" greyed out after returning, then "Record".
5. `fat_name`: fixed as asked (`lower()`, trailing dots only). The test (Straße/Strasse, trailing space) would fail on rc.10.

New findings (none is a MUST):
1. SHOULD: the uplink is judged by the default route at the moment of the check. A rule on `wlan0` made while the laptop is on Ethernet, or offline, still counts as "one connection", and becomes "every network" only once Wi-Fi carries the route. Nothing false is said (the message names the connection, and status re-checks), but it underplays the risk. Fix: count only known bridge names (virbr, docker, br-, veth, podman, lxc…) as "one connection", or always treat `en*`, `eth*`, `wl*`, `ww*` as the uplink.
2. SHOULD: Arch's ufw ships the SSH profile as `SSH` (in `ufw-loginserver`), not `OpenSSH`. A rule made with `ufw allow SSH` is seen but not removed, so it still fails closed (`ssh on` refuses, `apply` exits 1). This is not new in rc.11, but it is the form this distro actually produces, and it is why the VM could not create the logged-OpenSSH case. Fix: delete the `SSH` app forms too.
3. SHOULD (evidence, not code): the VM line for the `virbr0` rule records `ssh=lan`. With that rule in place the code gives reach `one`, which `state` prints as `ssh=unknown`; `ssh=lan` there would contradict the "that one connection" message on the same line. Correct the line or re-run that step. The logged-OpenSSH fix also has no real-ufw evidence, only the stubbed test.
4. NICE: `lower()` now folds slightly less than an exFAT drive may (`ς`/`σ`, `ſ`/`s`, which `casefold` covered). A file renamed only that way could be cleared from the single copy, and is then reported as missing rather than lost silently. Very unlikely.
5. NICE: a stale `mic["btn"]` is kept after leaving the page; harmless, since it is replaced when the page is rebuilt.
