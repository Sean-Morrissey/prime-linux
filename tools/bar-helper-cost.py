#!/usr/bin/env python3
"""Measure what Prime's bar helpers cost in CPU, without drawing a bar (D62).

Runs every `custom/*` module's `exec` from a waybar config the way waybar does:
modules with an "interval" are re-run through `sh -c` on that interval; modules
without one are started once and kept running (continuous mode). At the end, every
helper is stopped and the CPU time of all of them (and their children) is summed.

  tools/bar-helper-cost.py [--config FILE] [--seconds N] [--layer DIR] [--json]

--layer points `~/.local/share/prime-linux/layer` at a checkout, so a candidate can
be measured without installing it. Run it in a desktop session (it needs the same
environment the bar has). Output: CPU seconds per module and as % of one core.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import resource
import signal
import subprocess
import sys
import time


def load_jsonc(path: str) -> dict:
    text = open(path, encoding="utf-8").read()
    out, i, n, in_str = [], 0, len(text), False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if c == '"':
                in_str = False
        elif c == '"':
            in_str = True; out.append(c)
        elif text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        elif text.startswith("/*", i):
            i = text.find("*/", i + 2) + 2; continue
        else:
            out.append(c)
        i += 1
    return json.loads(re.sub(r",(\s*[}\]])", r"\1", "".join(out)))


def modules(cfg: dict) -> list[str]:
    names: list[str] = []
    def walk(items):
        for m in items:
            if m.startswith("group/"):
                walk(cfg.get(m, {}).get("modules", []))
            elif m not in names:
                names.append(m)
    for key in ("modules-left", "modules-center", "modules-right"):
        walk(cfg.get(key, []))
    return [m for m in names if m.startswith("custom/") and cfg.get(m, {}).get("exec")]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=os.path.join(os.path.dirname(__file__), "..", "layer/default/waybar/config.jsonc"))
    ap.add_argument("--seconds", type=float, default=300)
    ap.add_argument("--layer", default="")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    cfg = load_jsonc(a.config)
    if isinstance(cfg, list):
        cfg = cfg[0]
    layer = os.path.abspath(a.layer) if a.layer else ""
    plan = []
    for m in modules(cfg):
        cmd = cfg[m]["exec"]
        if layer:
            cmd = cmd.replace("~/.local/share/prime-linux/layer", layer)
        plan.append((m, cmd, cfg[m].get("interval")))

    usage: dict[str, float] = {m: 0.0 for m, _, _ in plan}
    runs: dict[str, int] = {m: 0 for m, _, _ in plan}
    lines: dict[str, int] = {m: 0 for m, _, _ in plan}
    live: dict[int, str] = {}
    pipes: dict[str, subprocess.Popen] = {}
    nxt: dict[str, float] = {}
    start = time.monotonic()

    def spawn(m: str, cmd: str, keep: bool) -> None:
        p = subprocess.Popen(["sh", "-c", cmd], stdout=subprocess.PIPE if keep else subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        live[p.pid] = m; runs[m] += 1
        if keep:
            os.set_blocking(p.stdout.fileno(), False)
            pipes[m] = p

    def reap(block: bool = False) -> None:
        while live:
            try:
                pid, _, ru = os.wait4(-1, 0 if block else os.WNOHANG)
            except ChildProcessError:
                return
            if pid == 0:
                return
            m = live.pop(pid, None)
            if m:
                usage[m] += ru.ru_utime + ru.ru_stime

    for m, cmd, iv in plan:
        if iv is None:
            spawn(m, cmd, keep=True)
        else:
            nxt[m] = start
    while time.monotonic() - start < a.seconds:
        now = time.monotonic()
        for m, cmd, iv in plan:
            if iv is not None and now >= nxt[m] and m not in live.values():
                spawn(m, cmd, keep=False); nxt[m] = now + float(iv)
        for m, p in pipes.items():
            try:
                chunk = os.read(p.stdout.fileno(), 65536)
                lines[m] += chunk.count(b"\n")
            except BlockingIOError:
                pass
        reap()
        time.sleep(0.05)
    for p in pipes.values():
        try:
            os.killpg(p.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
    deadline = time.monotonic() + 10
    while live and time.monotonic() < deadline:
        reap(); time.sleep(0.05)
    for pid in list(live):
        try:
            os.killpg(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    reap(block=True)

    elapsed = time.monotonic() - start
    total = sum(usage.values())
    rows = [{"module": m, "mode": "continuous" if iv is None else f"every {iv}s",
             "runs": runs[m], "updates": lines[m] if iv is None else runs[m],
             "cpu_s": round(usage[m], 3), "pct_core": round(100 * usage[m] / elapsed, 3)}
            for m, _, iv in plan]
    result = {"seconds": round(elapsed, 1), "cpu_s": round(total, 3),
              "pct_core": round(100 * total / elapsed, 3), "modules": rows}
    if a.json:
        print(json.dumps(result))
    else:
        for r in sorted(rows, key=lambda r: -r["cpu_s"]):
            print(f"  {r['module']:<22} {r['mode']:<12} runs {r['runs']:>5}  cpu {r['cpu_s']:>8.3f}s  {r['pct_core']:>6.2f}% core")
        print(f"  TOTAL {result['cpu_s']:.3f}s CPU over {result['seconds']}s = {result['pct_core']:.2f}% of one core")
    return 0


if __name__ == "__main__":
    sys.exit(main())
