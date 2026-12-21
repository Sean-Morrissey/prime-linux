#!/usr/bin/env bash
# tests/check-detect.sh — what Prime finds in a computer (layer/addons/_lib/detect.sh),
# the packs it suggests for it (SUGGEST_WHEN in addon.conf, prime-addon suggest), and
# what the installer says about them. Fake /sys trees (PRIME_SYS_ROOT), a throwaway
# HOME and a PATH of plain tools only: nothing on this machine is read or changed.
#   bash tests/check-detect.sh
set -u
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"; L="$REPO/layer"; fail=0; pass=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -6; fail=$((fail+1)); fi; }

# A PATH with the plain tools the scripts use and none of this machine's apps
# (no steam, flatpak, browser, lpstat or xdg-settings unless a test adds a fake one).
mkdir -p "$T/bin"
for c in bash sh env readlink dirname basename mkdir grep sed awk paste tr cat id timeout sort head tail cut wc mktemp rm ln printf python3 jq chmod touch find ls; do
    p="$(command -v "$c")" && ln -s "$p" "$T/bin/$c"
done
export PATH="$T/bin" HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
export XDG_DATA_HOME="$T/home/.local/share" XDG_DATA_DIRS="$T/share" XDG_CACHE_HOME="$T/home/.cache" XDG_RUNTIME_DIR="$T/run"
unset PRIME_DETECT PRIME_SYS_ROOT
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"

# ── fake computers ───────────────────────────────────────────────────────────
gpu() {   # gpu <machine> <pci address> <vendor> <class> <boot_vga> [vram bytes] [vendor-of-memory]
    local d="$T/sys/$1/bus/pci/devices/0000:$2" n
    mkdir -p "$d"; echo "0x$3" > "$d/vendor"; echo "0x$4" > "$d/class"; echo "$5" > "$d/boot_vga"
    [ -n "${6:-}" ] && echo "$6" > "$d/mem_info_vram_total"
    [ -n "${7:-}" ] && echo "$7" > "$d/mem_info_vram_vendor"
    n="$(find "$T/sys/$1/class/drm" -maxdepth 1 -name 'card*' 2>/dev/null | wc -l)"
    mkdir -p "$T/sys/$1/class/drm/card$n"; ln -s "$d" "$T/sys/$1/class/drm/card$n/device"
}
battery() { local d="$T/sys/$1/class/power_supply/$2"; mkdir -p "$d"; echo Battery > "$d/type"; [ -n "${3:-}" ] && echo "$3" > "$d/scope"; return 0; }
bt()      { mkdir -p "$T/sys/$1/class/bluetooth/hci0"; }
usb()     { local d="$T/sys/$1/bus/usb/devices/1-$2:1.0"; mkdir -p "$d"; echo "$3" > "$d/bInterfaceClass"; }
touch_in() {   # a touchscreen: INPUT_PROP_DIRECT, and X/Y plus the multi-touch slots
    local d="$T/sys/$1/class/input"
    mkdir -p "$d/input7/capabilities" "$d/input3/capabilities"
    echo 2 > "$d/input7/properties"; echo 260800000000003 > "$d/input7/capabilities/abs"
    echo 0 > "$d/input3/properties"; echo 260800000000003 > "$d/input3/capabilities/abs"   # a touchpad: not direct
}
dmi()     { mkdir -p "$T/sys/$1/class/dmi/id"; echo "$2" > "$T/sys/$1/class/dmi/id/sys_vendor"; echo "$3" > "$T/sys/$1/class/dmi/id/product_name"; }

G16=17095983104   # what a 16 GB card reports
gpu desk-amd 03:00.0 1002 030000 1 $G16 samsung; bt desk-amd
battery desk-amd hidpp_battery_0 Device       # a wireless mouse's battery: not a laptop
dmi desk-amd "Example Boards Inc." "Tower 7"
gpu desk-nvidia 01:00.0 10de 030000 1; dmi desk-nvidia "Example Boards Inc." "System Product Name"
gpu intel-laptop 00:02.0 8086 030000 1; battery intel-laptop BAT0; usb intel-laptop 6 0e; touch_in intel-laptop; bt intel-laptop
gpu apu-laptop c4:00.0 1002 030000 1 536870912; battery apu-laptop BAT1 System; usb apu-laptop 3 0e
gpu hybrid 00:02.0 8086 030000 1; gpu hybrid 01:00.0 10de 030200 0; battery hybrid BAT0; usb hybrid 2 07
gpu vm 00:01.0 1234 030000 1; dmi vm QEMU "Standard PC (Q35 + ICH9, 2009)"
gpu arc 00:02.0 8086 030000 0; gpu arc 03:00.0 8086 030000 1
gpu arc-only 03:00.0 8086 030000 1
gpu apu-2g 07:00.0 1002 030000 1 2147483648
gpu apu-plus-card 03:00.0 1002 030000 1 $G16 hynix; gpu apu-plus-card 14:00.0 1002 030000 0 536870912
gpu old-two 01:00.0 1002 030000 1; gpu old-two 02:00.0 1002 030000 0    # no amdgpu figures: two chips
mkdir -p "$T/sys/empty"

DET=". $L/addons/_lib/detect.sh"
on() { PRIME_SYS_ROOT="$T/sys/$1" bash -c "$DET; detect_list" | paste -sd' '; }
is() { PRIME_SYS_ROOT="$T/sys/$1" bash -c "$DET; detect_test $2"; }
sum() { PRIME_SYS_ROOT="$T/sys/$1" bash -c "$DET; detect_summary"; }

echo "== what each computer is"
ck "desktop, one AMD card: AMD, a card, 16 GB, Bluetooth; not a laptop" "[ \"\$(on desk-amd)\" = 'gpu:amd gpu:discrete bluetooth vram:16' ]"
ck "desktop, one NVIDIA card: NVIDIA, a card"          "[ \"\$(on desk-nvidia)\" = 'gpu:nvidia gpu:discrete' ]"
ck "Intel-only laptop: laptop, Intel, no card; camera, touchscreen" "[ \"\$(on intel-laptop)\" = 'laptop gpu:intel camera bluetooth touchscreen' ]"
ck "AMD APU-only laptop: built-in graphics are not a card" "[ \"\$(on apu-laptop)\" = 'laptop gpu:amd camera' ]"
ck "Intel + NVIDIA laptop: both, and a card; USB printer" "[ \"\$(on hybrid)\" = 'laptop gpu:intel gpu:nvidia gpu:discrete printer' ]"
ck "virtual machine: vm, no graphics vendor, no card"  "[ \"\$(on vm)\" = vm ]"
ck "Intel Arc card beside Intel graphics: a card"      "is arc gpu:discrete"
ck "Intel Arc card alone: a card (not at 00:02.0)"     "is arc-only gpu:discrete"
ck "AMD built-in graphics with a 2 GB share: not a card" "! is apu-2g gpu:discrete"
ck "AMD built-in graphics plus an AMD card: a card"    "is apu-plus-card gpu:discrete"
ck "two AMD chips the kernel gives no figures for: a card" "is old-two gpu:discrete"
ck "nothing there: no tests true, no error"            "[ -z \"\$(on empty)\" ]"
ck "Intel isn't read as AMD (\"ati\" in Corporation)"  "! is intel-laptop gpu:amd"
ck "vram: at least N, by the size cards are sold in"   "is desk-amd vram:16 && is desk-amd vram:8 && ! is desk-amd vram:17"
ck "vram: unknown is false"                            "! is desk-nvidia vram:1 && ! is vm vram:1"
ck "a battery that powers only a mouse isn't a laptop" "! is desk-amd laptop"
ck "summary: desktop with a card"                      "[ \"\$(sum desk-amd)\" = 'Desktop · AMD graphics card (16 GB) · Bluetooth' ]"
ck "summary: hybrid laptop"                            "[ \"\$(sum hybrid)\" = 'Laptop · Intel and NVIDIA graphics · printer' ]"
ck "summary: laptop with built-in graphics"            "[ \"\$(sum apu-laptop)\" = 'Laptop · AMD graphics · camera' ]"
ck "summary: virtual machine"                          "[ \"\$(sum vm)\" = 'Virtual machine' ]"
ck "safe under set -eu (the installer sources it)"     "PRIME_SYS_ROOT=$T/sys/empty bash -c 'set -euo pipefail; $DET; detect_list; detect_summary; detect_test gpu:discrete || true; detect_test vram:4 || true; detect_test app:nothing-here || true'"

echo "== apps and browsers"
mkdir -p "$T/share/applications" "$T/fakes"
printf '#!/bin/sh\nexit 0\n' > "$T/fakes/steam"; chmod +x "$T/fakes/steam"
touch "$T/share/applications/org.example.Tool.desktop"
ck "app:<command>"                                     "PATH=$T/fakes:\$PATH bash -c '$DET; detect_test app:steam' && ! bash -c '$DET; detect_test app:steam'"
ck "app:<desktop id> (XDG_DATA_DIRS)"                  "bash -c '$DET; detect_test app:org.example.Tool.desktop && ! detect_test app:none.desktop'"
export FLATPAK_USER_DIR="$T/user-flatpak" FLATPAK_SYSTEM_DIR="$T/system-flatpak"
printf '#!/bin/sh\ntouch "$HOME/flatpak-wrote-state"\nexit 1\n' > "$T/fakes/flatpak"; chmod +x "$T/fakes/flatpak"
ck "absent Flatpak query leaves no state" "PATH=$T/fakes:\$PATH bash -c '$DET; ! detect_test app:org.other.App' && [ ! -e $HOME/flatpak-wrote-state ]"
for root in "$FLATPAK_USER_DIR" "$FLATPAK_SYSTEM_DIR"; do
    mkdir -p "$root/app/com.valvesoftware.Steam/current/active"
    touch "$root/app/com.valvesoftware.Steam/current/active/metadata"
    ck "app:<flatpak id> in $(basename "$root")" "PATH=$T/fakes:\$PATH bash -c '$DET; detect_test app:com.valvesoftware.Steam && ! detect_test app:org.other.App'"
    rm -f "$root/app/com.valvesoftware.Steam/current/active/metadata"
done
rm -f "$T/fakes/steam" "$T/fakes/flatpak"
ck "no browser at all: browser is false"               "! PRIME_SYS_ROOT=$T/sys/empty bash -c '$DET; detect_test browser'"
mkdir -p "$T/ff"; printf '#!/bin/sh\n' > "$T/ff/firefox"; chmod +x "$T/ff/firefox"
ck "a browser on prime-browser's list counts"          "PATH=$T/ff:\$PATH PRIME_SYS_ROOT=$T/sys/empty bash -c '$DET; detect_test browser'"
printf '#!/bin/sh\necho vivaldi-stable.desktop\n' > "$T/fakes/xdg-settings"; chmod +x "$T/fakes/xdg-settings"
ck "a default browser whose app is gone doesn't count" "! PATH=$T/fakes:\$PATH PRIME_SYS_ROOT=$T/sys/empty bash -c '$DET; detect_test browser'"
touch "$T/share/applications/vivaldi-stable.desktop"
ck "the default web browser counts"                    "PATH=$T/fakes:\$PATH PRIME_SYS_ROOT=$T/sys/empty bash -c '$DET; detect_test browser'"
rm -f "$T/fakes/xdg-settings"

echo "== PRIME_DETECT, SUGGEST_WHEN"
ck "PRIME_DETECT replaces looking"                     "PRIME_DETECT='laptop gpu:discrete' PRIME_SYS_ROOT=$T/sys/desk-amd bash -c '$DET; detect_test laptop && ! detect_test gpu:amd && [ \"\$(detect_list | paste -sd\" \")\" = \"laptop gpu:discrete\" ]'"
ck "PRIME_DETECT=\"\" means nothing found"             "PRIME_DETECT= PRIME_SYS_ROOT=$T/sys/desk-amd bash -c '$DET; ! detect_test gpu:amd && [ -z \"\$(detect_list)\" ]'"
w() { PRIME_DETECT="$1" bash -c "$DET; detect_when '$2'"; }
ck "every term must be true"                           "w 'laptop bluetooth' 'laptop bluetooth' && ! w 'laptop' 'laptop bluetooth'"
ck "| inside a term is either"                         "w 'app:steam' 'gpu:discrete|app:steam' && w 'gpu:discrete' 'gpu:discrete|app:steam' && ! w 'laptop' 'gpu:discrete|app:steam'"
ck "terms and alternatives together"                   "w 'laptop camera' 'laptop camera|touchscreen' && ! w 'camera' 'laptop camera|touchscreen'"
ck "vram:N against a detected size"                    "w 'vram:16' 'vram:8' && ! w 'vram:16' 'vram:24'"
ck "empty, blank or unknown: never suggested"          "! w 'laptop' '' && ! w 'laptop' '   ' && ! w 'laptop' 'flying-car' && ! w 'laptop' '|'"

echo "== prime-addon detect / suggest"
A="$L/bin/prime-addon"
ck "detect prints the true tests"                      "[ \"\$(PRIME_SYS_ROOT=$T/sys/hybrid $A detect | paste -sd' ')\" = 'laptop gpu:intel gpu:nvidia gpu:discrete printer' ]"
ck "detect --json: the tests and a plain summary"      "PRIME_SYS_ROOT=$T/sys/apu-laptop $A detect --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d == {\"summary\": \"Laptop · AMD graphics · camera\", \"tests\": [\"laptop\", \"gpu:amd\", \"camera\"]}, d'"
sug() { PRIME_SYS_ROOT="$T/sys/$1" "$A" suggest --json | python3 -c 'import json,sys; print(" ".join(x["name"] for x in json.load(sys.stdin)))'; }
for m in desk-amd desk-nvidia hybrid; do
    ck "$m: Gaming suggested, nothing else"            "[ \"\$(sug $m)\" = gaming ]"
done
for m in intel-laptop apu-laptop vm; do
    ck "$m: nothing suggested"                         "[ -z \"\$(sug $m)\" ]"
done
ck "suggest --json names, titles and why"              "PRIME_DETECT=gpu:discrete $A suggest --json | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[0][\"title\"] == \"Gaming\" and \"graphics card\" in d[0][\"why\"], d'"
ck "Steam already here: Gaming suggested on a laptop"  "PATH=$T/fakes:\$PATH; printf '#!/bin/sh\n' > $T/fakes/steam; chmod +x $T/fakes/steam; [ \"\$(sug apu-laptop)\" = gaming ]; r=\$?; rm -f $T/fakes/steam; exit \$r"
ck "suggest and detect write nothing (installer dry run)" "[ -z \"\$(ls -A $HOME)\" ]"
ck "the list marks a suggestion"                       "PRIME_SYS_ROOT=$T/sys/desk-amd $A list | grep -E '^ +\[off\] +gaming .*suggested for this computer' && ! PRIME_SYS_ROOT=$T/sys/desk-amd $A list | grep -E '(coding|student|creator|ai) .*suggested'"
echo gaming >> "$HOME/.config/prime/addons"
for m in desk-amd desk-nvidia hybrid; do
    ck "$m with Gaming on: nothing suggested"          "[ -z \"\$(sug $m)\" ]"
done
ck "…and the list no longer marks it"                  "! PRIME_SYS_ROOT=$T/sys/desk-amd $A list | grep -q suggested"
ck "…and plain suggest says so"                        "PRIME_SYS_ROOT=$T/sys/desk-amd $A suggest | grep -q 'Nothing to suggest for this computer'"
sed -i '/^gaming$/d' "$HOME/.config/prime/addons"
P="$HOME/.config/prime/addons.d"
mkdir -p "$P/studio" "$P/plain"
printf 'TITLE="My studio"\nDESCRIPTION="mine"\nSUGGEST_WHEN="camera laptop|touchscreen"\nSUGGEST_WHY="It has a camera"\n' > "$P/studio/addon.conf"
printf 'TITLE="Plain"\nDESCRIPTION="no rule"\n' > "$P/plain/addon.conf"
ck "a personal add-on can be suggested too"            "[ \"\$(PRIME_DETECT='camera laptop' $A suggest --json | python3 -c 'import json,sys; print([(x[\"name\"], x[\"why\"]) for x in json.load(sys.stdin)])')\" = \"[('studio', 'It has a camera')]\" ]"
ck "a rule isn't carried over to the next add-on (load resets it)" "! PRIME_DETECT='gpu:discrete camera laptop' $A suggest | grep -E '^ +(plain|student|coding|ai|creator) '"
ck "Coding, Student, Creator and AI have no rule (they are choices)" "for a in coding student creator ai; do ! grep -q '^SUGGEST_WHEN' $L/addons/\$a/addon.conf || exit 1; done"
ck "suggest never installs or switches on"             "PRIME_DETECT=gpu:discrete $A suggest >/dev/null && ! grep -qx gaming $HOME/.config/prime/addons && [ ! -e $HOME/.local/state/prime/packs/gaming.installed ]"

echo "== the installer (its functions; install.sh itself is never run here)"
# shellcheck disable=SC2034  # suggest_report (from install.sh) reads it
SRC="$REPO"
info() { printf '    %s\n' "$*"; }
eval "$(sed -n '/^browser_pkg() {/,/^}/p; /^suggest_report() {/,/^}/p' "$REPO/install.sh")"
. "$L/addons/_lib/detect.sh"
ck "no browser: the packages step adds firefox"        "[ \"\$(PRIME_DETECT=gpu:amd browser_pkg)\" = firefox ]"
ck "a browser here: nothing added"                     "[ -z \"\$(PRIME_DETECT='gpu:amd browser' browser_pkg)\" ]"
ck "firefox stays out of the base package list"        "! grep -qx firefox $REPO/os/arch/packages.txt"
ck "install says it in one line, and adds it to the list" "grep -q 'No web browser on this computer: adding Firefox' $REPO/install.sh && grep -q 'missing+=(\"\$BROWSER_PKG\")' $REPO/install.sh"
ck "suggestions: heading, each with why, Welcome offers them" "out=\$(PRIME_DETECT=gpu:discrete suggest_report); echo \"\$out\"; [ \"\$(head -1 <<<\"\$out\")\" = '    Suggested for this computer:' ] && grep -qx '      Gaming — This computer has a graphics card for games.*' <<<\"\$out\" && tail -1 <<<\"\$out\" | grep -q 'Welcome offers these at your first login'"
ck "…nothing to suggest: nothing printed"              "[ -z \"\$(PRIME_DETECT=laptop suggest_report)\" ]"
ck "…and nothing switched on"                          "! grep -qx gaming $HOME/.config/prime/addons"
ck "the report is printed after a finished install, dry run too" "awk '/Prime Linux is installed/{f=1} f && /^suggest_report\$/{ok=1} END{exit !ok}' $REPO/install.sh"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
