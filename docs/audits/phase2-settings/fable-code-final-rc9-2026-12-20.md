# Fable 5.2 final code audit — signed rc.9 (2026-12-20)

Auditor: Fable 5.2, read-only static review of `git diff v2026.12.2-rc.7 v2026.12.2-rc.9 -- layer tests tools`. No suites, installers or updaters were run.

**GATE: FAIL** — one MUST.

C1–C6 and C8–C11 are fixed, each with a test that proves its effect. C7 is partly fixed (finding 1).

1. **MUST — logged ufw rules are ignored.** When a rule has `log`, ufw writes the action as `allow_log`, `allow_log-all`, `deny_log` or `limit_log`; confirmed in the installed `backend_iptables.py` (`action += "_" + r.logtype`). `ufw_rules` and `ssh_reach` only match the bare actions. So after `ufw allow log 22/tcp`, Prime reports home network only and doesn't remove the rule, and a `deny_log` before the LAN allows slips past the C7 ordering check. Fix: strip the suffix in `ufw_tuples`.
2. SHOULD — the D59 fix turns a LAN-restricted interface rule (`allow in on eth0 from 192.168.1.0/24 … 22`) into "every network" and "can't tell", which fails the update again. Keep LAN sources as LAN; only replace an any source.
3. SHOULD — any other one-connection rule (`virbr0`, `docker0`, `lo`) still shows "Open to every network" and fails the update's firewall check when SSH is on.
4. SHOULD — FAT/exFAT single-copy backups: names the drive stores differently (a trailing dot, a case-only rename) get pruned and reported as missing on every run.
5. NICE — a listing line the inventory regex can't parse is treated as deleted and pruned silently.
6. NICE — an interrupted install followed by a release that changes that file can overwrite the kept original.
7. SHOULD (D58) — the handling is sound, and rc.8→rc.9+ fast-forwards. Hazard: the local rc.6/rc.7 tags and the `foundation/phase-1` branch still reach the withdrawn image, so `git push --tags` or pushing that branch would publish it.
8. NICE — the gate doc names the laptop model and says both real machines run Tailscale with SSH on; consider generic wording before the PR. `71e4fc8` and its test comment say D58 where D59 is meant.

No problems found in privilege use, quoting or exit-status handling.
