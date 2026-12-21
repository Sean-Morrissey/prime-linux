#!/usr/bin/env bash
# tests/check-gaming-tools.sh — the graphics card tuner (LACT) and the processor speed
# tool (cpupower) come with the Gaming pack, not the base install; LACT's root service
# starts only when someone opens it, and an update switches it off once on computers
# where the old installer switched it on for nobody; Prime Control and Settings say
# where the controls come from; the reverse-engineering tools are gone; the Steam and
# Proton report lives in the Gaming pack. Everything runs on copies, a --root folder
# and stand-in commands: nothing on this computer changes.
#   bash tests/check-gaming-tools.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; L="$REPO/layer"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -8; fail=$((fail+1)); fi; }
G="$L/addons/gaming"

# ── A1: the base lists and the installer ────────────────────────────────────
ck "lact and cpupower are not in the base package lists" \
   "! grep -qxE 'lact|cpupower' '$REPO/os/arch/packages.txt' && ! grep -qxE 'lact|cpupower' '$REPO/os/cachyos/archiso/packages_prime.x86_64'"
ck "the installer no longer switches LACT's service on" "! grep -n 'lactd' '$REPO/install.sh'"
ck "the Gaming pack installs cpupower everywhere and lact for AMD, Intel and NVIDIA's own driver" \
   "( . '$G/addon.conf'; [[ \" \$PACKAGES \" == *' cpupower '* ]] \
     && for v in \"\$PACKAGES_AMD\" \"\$PACKAGES_INTEL\" \"\$PACKAGES_NVIDIA\"; do [[ \" \$v \" == *' lact '* ]] || exit 1; done \
     && [[ \" \$PACKAGES_NOUVEAU \$PACKAGES_NONE \$PACKAGES \" != *' lact '* ]] )"
ck "turning the pack on never switches LACT's service on (no root service by default)" \
   "! sed -n '/^setup()/,/^}/p' '$G/bin/prime-gaming' | grep -n lactd"
ck "the Gaming menu has a 'Graphics card fans and power' row that opens prime-gaming lact" \
   "jq -e '.sections[].items[] | select(.label == \"Graphics card fans and power\" and (.cmd | endswith(\"addons/gaming/bin/prime-gaming lact\")))' '$G/menu.json'"

# ── A1: prime-gaming lact and its health-check line, with stand-in commands ──
W="$T/w"; mkdir -p "$W/layer/addons" "$W/layer/bin" "$T/fake" "$T/sys" "$T/h/.local/state/prime"
cp -R "$L/addons/_lib" "$G" "$W/layer/addons/"
# the helper puts the system folders first on PATH; the copy lets the stand-ins win
sed -i 's|^PATH="/usr/local/bin:/usr/bin:/bin:\$PATH"$|:|' "$W/layer/addons/gaming/bin/prime-gaming"
PG="$W/layer/addons/gaming/bin/prime-gaming"
# only the tools it needs, so this computer's own lact is never found
for t in bash env grep sed cat mkdir readlink dirname setsid id tr date sleep rm touch head cut python3 which; do
    p="$(command -v "$t")" && ln -s "$p" "$T/sys/$t"
done
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$T/fake/$1"; chmod +x "$T/fake/$1"; }
fake systemctl 'echo "systemctl $*" >> "$LOG"; case "$*" in
  "is-active --quiet lactd.service") [ -e "$STATE/active" ] ;;
  "is-enabled --quiet lactd.service") [ -e "$STATE/enabled" ] ;;
  "enable --now lactd.service") [ -e "$STATE/broken" ] && exit 1; touch "$STATE/active" "$STATE/enabled" ;;
  *) exit 1 ;; esac'
fake sudo 'echo "sudo $*" >> "$LOG"; [ "$1" = -A ] && shift; exec "$@"'
fake lactbin 'echo "lact $*" >> "$LOG"'
fake notify-send 'echo "notify $*" >> "$LOG"'
printf '#!/bin/bash\necho "panel $*" >> "$LOG"\n' > "$W/layer/bin/prime-panel"; chmod +x "$W/layer/bin/prime-panel"
mkdir -p "$T/state"
pg() { env -i PATH="$T/fake:$T/sys" HOME="$T/h" USER=tester LOG="$T/log" STATE="$T/state" "$@" </dev/null; }
reset() { rm -f "$T/log" "$T/state"/*; : > "$T/log"; rm -f "$T/fake/lact"; }
with_lact() { cp "$T/fake/lactbin" "$T/fake/lact"; }
waitfor() { for _ in $(seq 50); do grep -q "$1" "$T/log" && return 0; sleep .05; done; return 1; }
printf 'pkg hyprland\n' > "$T/h/.local/state/prime/install.manifest"

reset
ck "without LACT it says the Gaming pack adds it, and asks for no password" \
   "! pg '$PG' lact && grep -q 'notify.*Gaming pack' '$T/log' && ! grep -q '^sudo' '$T/log'"
reset; with_lact; touch "$T/state/active"
ck "with its service on, it opens LACT straight away (no password)" \
   "pg '$PG' lact && waitfor '^lact gui' && ! grep -q '^sudo' '$T/log'"
reset; with_lact
ck "opened from a menu or button with the service off, it asks in a Prime window" \
   "pg WAYLAND_DISPLAY=wayland-1 '$PG' lact && grep -q '^panel --title Graphics card fans and power .* lact\$' '$T/log' && ! grep -q '^sudo' '$T/log'"
reset; with_lact
ck "in that window: one password prompt switches the service on, says why, then opens LACT" \
   "pg PRIME_PANEL=1 '$PG' lact > '$T/said' && [ \$(grep -c '^sudo' '$T/log') = 1 ] \
    && grep -qx 'sudo -A systemctl enable --now lactd.service' '$T/log' && waitfor '^lact gui' \
    && grep -q 'administrator' '$T/said' && grep -q '^@ok' '$T/said'"
ck "Prime's uninstall record learns it switched the service on (once, even opened twice)" \
   "pg PRIME_PANEL=1 '$PG' lact >/dev/null && [ \$(grep -cx 'service lactd.service' '$T/h/.local/state/prime/install.manifest') = 1 ] \
    && [ \$(grep -c '^sudo' '$T/log') = 1 ]"
reset; with_lact; touch "$T/state/enabled" "$T/state/broken"; sed -i '/lactd/d' "$T/h/.local/state/prime/install.manifest"
ck "if the service won't start: says so, doesn't open LACT, and an already-on service isn't recorded as Prime's" \
   "! pg PRIME_PANEL=1 '$PG' lact > '$T/said' && grep -q \"didn't start\" '$T/said' && sleep .3 && ! grep -q '^lact gui' '$T/log' \
    && ! grep -q lactd '$T/h/.local/state/prime/install.manifest'"
reset; with_lact
ck "health check: the service being off is a suggestion, not a problem" \
   "pg PRIME_GPU=amd '$PG' check 2>/dev/null | grep -P '^warn\tGraphics card fans and power' && ! pg PRIME_GPU=amd '$PG' check 2>/dev/null | grep -P '^bad\tGraphics card fans'"
touch "$T/state/active"
ck "health check: the service on is reported as ready" "pg PRIME_GPU=amd '$PG' check 2>/dev/null | grep -P '^ok\tGraphics card fans and power'"
reset
ck "health check: no LACT, no line about it (the package check covers a missing one)" "! pg PRIME_GPU=amd '$PG' check 2>/dev/null | grep -q 'Graphics card fans'"

# ── A1: existing installs — the update's root-side step, under --root ───────
sysinst() { bash "$L/system/install-system.sh" install --no-enable --no-security --user alex --root "$1"; }
mkroot() {   # mkroot DIR gaming|plain existing|fresh — an rc.2 computer with LACT's service on
    mkdir -p "$1/etc/systemd/system/multi-user.target.wants" "$1/home/alex/.config/prime" "$1/var/lib/prime-linux/updates"
    echo "alex:x:1000:1000::/home/alex:/bin/bash" > "$1/etc/passwd"
    printf '# enabled add-ons\n%s\n' "$([ "$2" = gaming ] && echo gaming || echo coding)" > "$1/home/alex/.config/prime/addons"
    [ "$3" = existing ] && echo 1790000000 > "$1/var/lib/prime-linux/updates/installed-at"
    ln -s /usr/lib/systemd/system/lactd.service "$1/etc/systemd/system/multi-user.target.wants/lactd.service"
}
WANTS=etc/systemd/system/multi-user.target.wants/lactd.service
mkroot "$T/r1" plain existing
ck "an update, Gaming pack off: LACT's service is switched off, in one plain line" \
   "sysinst '$T/r1' > '$T/said' 2>&1 && [ ! -e '$T/r1/$WANTS' ] && [ \$(grep -c 'switched off' '$T/said') = 1 ] && grep -q 'Gaming pack' '$T/said'"
ln -s /usr/lib/systemd/system/lactd.service "$T/r1/$WANTS"
ck "only once: switched on again later (by the person), the next update leaves it" \
   "sysinst '$T/r1' > '$T/said' 2>&1 && [ -L '$T/r1/$WANTS' ] && ! grep -q 'switched off' '$T/said'"
ck "the update asks for the root step until that one review is done, then not" \
   "bash '$L/system/install-system.sh' needs-update --root '$T/r1' && rm '$T/r1/var/lib/prime-linux/lactd-reviewed' \
    && ! bash '$L/system/install-system.sh' needs-update --root '$T/r1' > '$T/said' && grep -q 'graphics card service' '$T/said'"
mkroot "$T/r2" gaming existing
ck "an update, Gaming pack on: the service is left on" "sysinst '$T/r2' > '$T/said' 2>&1 && [ -L '$T/r2/$WANTS' ] && ! grep -q 'switched off' '$T/said'"
mkroot "$T/r3" plain existing
mkdir -p "$T/r3/home/sam/.config/prime" "$T/r3/var/lib/prime-linux"; echo "sam:x:1001:1001::/home/sam:/bin/bash" >> "$T/r3/etc/passwd"
echo gaming > "$T/r3/home/sam/.config/prime/addons"; printf 'alex\nsam\n' > "$T/r3/var/lib/prime-linux/users"
ck "another Prime account here games: the service is left on" "sysinst '$T/r3' >/dev/null 2>&1 && [ -L '$T/r3/$WANTS' ]"
mkroot "$T/r4" plain fresh
ck "a first install never touches a service it didn't switch on" "sysinst '$T/r4' > '$T/said' 2>&1 && [ -L '$T/r4/$WANTS' ] && [ -e '$T/r4/var/lib/prime-linux/lactd-reviewed' ]"
ck "the package itself is never removed by the update" "! grep -nE 'pacman -R[^#]*lact|lact[^#]*pacman -R' '$L/system/install-system.sh' '$L/bin/prime-update'"

# ── A1: Prime Control without the Gaming pack ────────────────────────────────
pc() { env -i PATH="$T/sys" HOME="$T/h" python3 -B -c "
import importlib.machinery, os
m = importlib.machinery.SourceFileLoader('prime_control', '$L/bin/prime-control').load_module()
$1"; }
ck "Prime Control: without cpupower the speed buttons say they come with the Gaming pack" \
   "pc \"assert 'Gaming pack' in m.cpu_tuning_note({'avail_governors': ['performance'], 'avail_epp': ['balance_power']})\""
ck "Prime Control: without LACT the graphics row says it comes with the Gaming pack" \
   "pc \"k, t = m.graphics_tuning({'installed': False, 'active': False}); assert k == 'note' and 'Gaming pack' in t, (k, t)\""
ck "Prime Control: with LACT its button opens it through the pack's helper (which starts the service)" \
   "pc \"k, a = m.graphics_tuning({'installed': True, 'active': False}); assert k == 'open' and a[1:] == ['lact'] and os.access(a[0], os.X_OK) and a[0].endswith('addons/gaming/bin/prime-gaming'), a\""

# ── A2: the reverse-engineering tools are gone ──────────────────────────────
ck "prime-rea and its menu section are gone" \
   "[ ! -e '$L/bin/prime-rea' ] && ! jq -e '.sections[] | select(.id == \"rea\")' '$L/default/menu.json'"
ck "nothing names prime-rea any more (layer, installer, tests, docs)" \
   "! git -C '$REPO' grep -nE 'prime-rea([^a-z-]|\$)' -- layer install.sh tests docs ':!docs/audits' ':!tests/check-gaming-tools.sh' ':!layer/migrations/1797874331.sh'"

# ── A3: the Steam and Proton report lives in the Gaming pack ────────────────
ck "prime-gaming-check is in the Gaming pack, not the base commands" \
   "[ -x '$G/bin/prime-gaming-check' ] && [ ! -e '$L/bin/prime-gaming-check' ]"
ck "its row is in the Gaming menu and not the base menu" \
   "jq -e '.sections[].items[] | select(.cmd | endswith(\"addons/gaming/bin/prime-gaming-check\"))' '$G/menu.json' \
    && ! grep -q 'prime-gaming-check' '$L/default/menu.json'"
ck "the installer and the updater no longer link either command" \
   "! grep -nE 'prime-(rea|gaming-check)\\b' '$REPO/install.sh' '$L/bin/prime-update'"

# ── A2/A3: the migration tidies old links, only Prime's ─────────────────────
M="$L/migrations/1797874331.sh"
H2="$T/m"; mkdir -p "$H2/.local/bin"
mig() { env -i PATH="/usr/bin:/bin" HOME="$H2" PRIME_LAYER="$L" PRIME_HOME="$H2/.local/share/prime-linux" bash -eu "$M"; }
ln -s "$L/bin/prime-rea" "$H2/.local/bin/prime-rea"
ln -s "$H2/.local/share/prime-linux/layer/bin/prime-gaming-check" "$H2/.local/bin/prime-gaming-check"
ck "the migration removes the old links into Prime's layer, and is safe to run twice" \
   "mig && mig && [ ! -L '$H2/.local/bin/prime-rea' ] && [ ! -L '$H2/.local/bin/prime-gaming-check' ]"
echo '#!/bin/sh' > "$H2/.local/bin/prime-rea"; ln -s /opt/elsewhere/prime-gaming-check "$H2/.local/bin/prime-gaming-check"
ck "a file of the person's own with those names is kept" \
   "mig && [ -f '$H2/.local/bin/prime-rea' ] && [ -L '$H2/.local/bin/prime-gaming-check' ]"
H3="$T/fresh"; mkdir -p "$H3"; fake gsettings ':'
ck "the older migration that linked them still succeeds on a fresh account, and links neither" \
   "env -i PATH='$T/fake:/usr/bin:/bin' HOME='$H3' PRIME_LAYER='$L' PRIME_NO_GSETTINGS=1 LOG=/dev/null STATE='$T/state' bash -eu '$L/migrations/1794284566.sh' \
    && [ -L '$H3/.local/bin/prime-control' ] && [ ! -e '$H3/.local/bin/prime-rea' ] && [ ! -e '$H3/.local/bin/prime-gaming-check' ]"

[ $fail = 0 ] && echo "check-gaming-tools: all passed" || echo "check-gaming-tools: $fail failed"
exit $fail
