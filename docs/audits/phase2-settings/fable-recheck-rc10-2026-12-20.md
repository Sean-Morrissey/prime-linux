# Fable 5.2 re-check of the rc.10 fixes (2026-12-20)

Scope: only `git diff v2026.12.2-rc.9 v2026.12.2-rc.10 -- layer tests` plus the rc.10 VM screenshots. Read-only; no suites run.

**RE-CHECK: PASS.** Every rc.9 MUST is fixed, and so are code findings 2–6 and visual findings 2–5. Each test would fail on rc.9. No new MUST.

New findings (all SHOULD unless noted):
1. A VPN-interface rule with a specific non-LAN source (`allow in on tailscale0 from 100.64.0.0/10 … 22`) reads as "every network" again. As a result, `ssh on` refuses and `apply` exits 1. Fix: a VPN interface stays `vpn:` whatever the source.
2. A logged app rule (`allow log OpenSSH`) is seen but never removed, so it fails closed: `ssh on` refuses and `apply` exits 1. Fix: also delete the logged OpenSSH forms. Neither this nor `limit_log` has a test.
3. The one-connection relaxation doesn't tell a bridge from the uplink. `allow in on wlan0 … 22` counts as "one connection", yet `ssh on` still prints "reachable from your home network only", which is a false promise on public Wi-Fi. Fix: the interface carrying the default route counts as everyone/unsure, and the "home network only" line is dropped when reach is `one`.
4. The microphone-test busy guard is rebuilt with the page. Leaving the page and returning mid-test lets a second recorder start. Fix: keep the guard on the window.
5. NICE: `fat_name` folds more than the drive does (`casefold`, trailing spaces). `lower()` and stripping only trailing dots would be closer.

Neither real machine has a rule that findings 1–3 affect (checked: their only interface rules are any-source `in_tailscale0`, and neither has a logged rule).
