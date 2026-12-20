# Request: Codex independent final audit, Phase 2 (Settings)

**Candidate:** signed private tag `v2026.12.2-rc.6` at `c86c31f10efce3f83d14b0238762727027053785`, on branch `settings/phase-2`. Evidence commits follow up to the current HEAD.

**Exact diff:** `git diff v2026.12.2-rc.5-commit..c86c31f`, where the rc.5 commit is `f11a8d4301a1e20be4cf3f414eaec61919a99fc7` (220 files, +20.5k/−1k). The main code is `layer/bin/prime-system-settings`, `layer/bin/prime-settings`, `layer/bin/prime-security`, `layer/bin/prime-backup`, `layer/bin/prime-lid` and `layer/bin/prime-locale-gen`, plus the new tests under `tests/` and `tests/vm/pages/`.

**Control inventory:**
- `docs/audits/phase2-settings/controls-2026-12-18.tsv` and `controls-2026-12-18.md`;
- one report per page: `docs/audits/phase2-settings/*-2026-12-1?.md` and `remaining-2026-12-20.md`;
- the screenshots in the same folder, listed with checksums in `SHA256SUMS`.

**Test logs:** the phase2-gate run passed 42/42 suites, plus 14 rc5-supplement suites (56 in all, every exit 0). The only skip was the optional author scan. Suites are listed in `tests.tsv`, with the HANDOFF gate set at `expected=42`.

**Signed-build results:** `docs/audits/phase2-settings/gate-2026-12-20.md`:
- the ProBook upgraded from rc.2;
- a clean install in a VM;
- the desktop upgraded from rc.3;
- Sean's at-the-screen checks.

**Remaining risks and exceptions:** the BACKLOG decisions D1–D50, the clean-up notes, and the "Gate finish" list in `docs/audits/phase2-settings/BACKLOG.md`.

## What to judge

1. Any dead button, control without a real backend effect, or missing setting that a first-10-users Settings app needs. Per HANDOFF row 17, each one keeps the gate open.
2. Correctness and safety bugs in the diff: privilege use (pkexec, sudo), shell quoting, undo/reset paths, error handling that hides failure, and any step that could change a real machine unexpectedly.
3. Tests that pass without proving the claimed effect.
4. Privacy: host hardware names, network names, personal paths or credentials committed in docs, screenshots or tests.

## Rules

Read-only. Do not run `tests/check-install.sh` or any install, uninstall, pack or checkup test outside a container. Do not touch `~/.local/share/prime-linux`, signing keys, Hermes or personal files. Do not push.

Report findings ranked most severe first. For each, give the file and line, a concrete failure scenario, and whether it blocks the gate.
