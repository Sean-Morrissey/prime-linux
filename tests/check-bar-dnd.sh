#!/usr/bin/env bash
# D63: the patched drag-and-drop bar copy is only used while it matches the system Waybar;
# otherwise Prime runs the system bar and says so once. Fake HOME and package database.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
ck() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# scenario NAME DND_VERSION SYSTEM_PKG BUILT_AFTER_INSTALL(1/0) → prints "<binary>|<notices>"
scenario() {
    local h="$T/$1"; mkdir -p "$h/home/.local/lib/waybar-dnd" "$h/pacman"
    [ -n "$3" ] && mkdir -p "$h/pacman/waybar-$3"
    printf '#!/bin/sh\necho "[2026-12-20 23:11:43.690] [info] JOURNAL_STREAM does not point to stderr, logging to console"\necho "Waybar v%s (branch dnd)"\n' "$2" > "$h/home/.local/lib/waybar-dnd/waybar"
    chmod +x "$h/home/.local/lib/waybar-dnd/waybar"
    if [ "$4" = 1 ]; then touch -d '2026-11-01' "$h/pacman/waybar-$3" 2>/dev/null; touch -d '2026-12-01' "$h/home/.local/lib/waybar-dnd/waybar"
    else touch -d '2026-11-01' "$h/home/.local/lib/waybar-dnd/waybar"; [ -n "$3" ] && touch -d '2026-12-01' "$h/pacman/waybar-$3"; fi
    HOME="$h/home" XDG_STATE_HOME="$h/home/.local/state" PRIME_PACMAN_LOCAL="$h/pacman" python3 - "$REPO/layer/bin/prime-bar" <<'PY'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("prime_bar", sys.argv[1])
spec = importlib.util.spec_from_loader("prime_bar", loader); m = importlib.util.module_from_spec(spec); loader.exec_module(m)
told = []
m._notify = lambda title, body: told.append(title)
picks = [m.waybar_bin(notice=True) for _ in range(3)]          # three bar starts
print(("dnd" if picks[0].endswith("waybar-dnd/waybar") else picks[0]) + "|" + str(len(told)) + "|" + str(len(set(picks))))
PY
}

echo "== matching copy is used"
r="$(scenario same 0.16.0-1-g034ed7f 0.16.0-3.1 1)"
ck "same Waybar version, built after the system one: drag-and-drop bar ($r)" "[ '$r' = 'dnd|0|1' ]"
echo "== drift falls back to the system bar, and says so once"
r="$(scenario newer 0.16.0-1-g034ed7f 0.16.1-1 1)"
ck "system moved to 0.16.1: system bar, one notice ($r)"           "[ '$r' = 'waybar|1|1' ]"
r="$(scenario rebuilt-pkg 0.16.0-1-g034ed7f 0.16.0-4 0)"
ck "system package updated after the copy was built: system bar, one notice ($r)" "[ '$r' = 'waybar|1|1' ]"
echo "== unknown stays as before"
r="$(scenario nopkg 0.16.0 '' 1)"
ck "no package record (not Arch): keep the copy, no notice ($r)"    "[ '$r' = 'dnd|0|1' ]"

echo; [ $fail = 0 ] && echo "bar dnd: all passed" || echo "bar dnd: $fail failed"
[ $fail = 0 ]
