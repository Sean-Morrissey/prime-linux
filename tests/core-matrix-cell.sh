#!/usr/bin/env bash
# One distribution's cell of the Core matrix, run INSIDE a disposable container by
# tests/core-matrix-in-container.sh as an ordinary user. Prints one line per check:
#   check <TAB> pass|fail|not tested|pending integration <TAB> detail
# Usage: core-matrix-cell.sh offline|main CORE_FOLDER
# Env from the runner: EXPECT_ID EXPECT_FAMILY EXPECT_PLAN (empty for no adapter)
set -u
phase=$1 core=$2
pc="$core/layer/bin/prime-core"
out=$(mktemp) err=$(mktemp)
trap 'rm -f "$out" "$err"' EXIT

row() { printf '%s\t%s\t%s\n' "$1" "$2" "$(printf '%s' "$3" | tr '\t\n' '  ' | cut -c1-240)"; }
# run <args...>: sets rc, $out, $err
run() { "$pc" "$@" >"$out" 2>"$err" </dev/null; rc=$?; }
traced() { grep -q Traceback "$err"; }
# expect <check> <code> <stdout|stderr pattern> <args...>
expect() {
    local check=$1 code=$2 pattern=$3; shift 3
    run "$@"
    if [ "$rc" = "$code" ] && ! traced && grep -qE -- "$pattern" "$out" "$err"; then
        row "$check" pass "exit $rc: $(cat "$out" "$err" | head -3)"
    else
        row "$check" fail "exit $rc (wanted $code /$pattern/): $(cat "$out" "$err" | head -4)"
    fi
}

if [ "$phase" = offline ]; then
    if [ -z "$EXPECT_FAMILY" ]; then
        row offline_install "not tested" "no package adapter on this distribution"
    else
        expect offline_install 27 "offline" install --yes ripgrep
    fi
    exit 0
fi

# ── detection ────────────────────────────────────────────────────────────────
run status --json
if [ $rc = 0 ] && python3 -c '
import json, sys
info = json.load(open(sys.argv[1]))
want_family = sys.argv[3] or None
sys.exit(0 if info["distribution"] == sys.argv[2] and info["family"] == want_family else 1)' "$out" "$EXPECT_ID" "$EXPECT_FAMILY"; then
    row detection pass "$(cat "$out")"
else
    row detection fail "exit $rc: $(cat "$out" "$err")"
fi
expect status_text 0 "$EXPECT_ID" status

# ── planning ─────────────────────────────────────────────────────────────────
if [ -n "$EXPECT_PLAN" ]; then
    expect plan_blender 0 "^(sudo )?${EXPECT_PLAN}\$" plan blender
else
    expect plan_blender 22 "No package adapter" plan blender
fi
expect plan_unknown_app 20 "not in Core's app list" plan photoshop
mkdir -p "$HOME/Documents/Two words"
expect plan_folder 0 "^xdg-open '$HOME/Documents/Two words'\$" open files "$HOME/Documents/Two words" --preview
# A container has no graphical session or terminal emulator: Core must either name
# one it found or say which it looked for.
run open terminal --preview
if { [ $rc = 0 ] && [ -s "$out" ]; } || { [ $rc = 24 ] && grep -q "Core looks for: xdg-terminal-exec" "$err"; }; then
    row plan_terminal pass "exit $rc: $(cat "$out" "$err")"
else
    row plan_terminal fail "exit $rc: $(cat "$out" "$err")"
fi
ok=1 detail=""
for pair in GNOME:gnome-control-center KDE:systemsettings XFCE:xfce4-display-settings Hyprland:nwg-displays; do
    XDG_CURRENT_DESKTOP=${pair%%:*} "$pc" open display --preview >"$out" 2>"$err" </dev/null; rc=$?
    if [ $rc = 24 ] && grep -q "${pair#*:}" "$err" && ! traced; then detail+="${pair%%:*}=graceful(24) "
    elif [ $rc = 0 ]; then detail+="${pair%%:*}=$(cat "$out") "
    else ok=0; detail+="${pair%%:*}=exit$rc "; fi
done
row plan_display "$([ $ok = 1 ] && echo pass || echo fail)" "$detail"

# ── packages ─────────────────────────────────────────────────────────────────
if [ -n "$EXPECT_FAMILY" ]; then
    if command -v rg >/dev/null; then
        row install_native fail "ripgrep was already installed before the test"
    else
        run install --yes ripgrep
        if [ $rc = 0 ] && rg --version >/dev/null 2>&1 && ! traced; then
            row install_native pass "$(head -1 "$out"); $(rg --version | head -1)"
        else
            row install_native fail "exit $rc: $(tail -3 "$out") $(tail -3 "$err")"
        fi
    fi
    expect install_needs_confirm 28 "no terminal to confirm" install git
    # A second account with no sudo rights.
    if out2=$(sudo -n -u nosudo -H env HOME=/home/nosudo "$pc" install --yes git 2>&1 </dev/null); then rc=0; else rc=$?; fi
    if [ $rc = 25 ] && grep -q "sudo needs a password" <<<"$out2"; then
        row install_no_sudo pass "exit 25: $out2"
    else
        row install_no_sudo fail "exit $rc: $out2"
    fi
    # Every native name in the catalogue, against this image's enabled repositories.
    audit=$(python3 - "$core/layer/lib" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import prime_distro as d
rel = d.detect()
tool = d.adapter(rel)
prefix = d.privilege_prefix()
missing, checked = [], 0
for app, entry in sorted(d.catalogue().items()):
    name = d.native_name(entry, rel)
    if name:
        checked += 1
        state = tool.query(name, prefix)
        if state != "yes":
            missing.append(f"{app}={name}:{state}")
print(("pass" if not missing else "fail") + "\t" + f"{checked} native names checked" +
      (f"; not available: {' '.join(missing)}" if missing else ""))
PY
)
    printf 'catalogue_audit\t%s\n' "$audit"
else
    expect install_native 22 "No package adapter" install --yes ripgrep
    row install_needs_confirm "not tested" "no package adapter"
    row install_no_sudo "not tested" "no package adapter"
    row catalogue_audit "not tested" "no package adapter"
fi

# ── portable actions ─────────────────────────────────────────────────────────
run run creator blender --preview
if [ $rc != 0 ] && grep -q "Install blender or the Flatpak org.blender.Blender" "$err" && ! traced; then
    row blender_absent_preview pass "exit $rc: $(cat "$err")"
elif command -v blender >/dev/null; then
    row blender_absent_preview "not tested" "blender is installed in this image"
else
    row blender_absent_preview fail "exit $rc: $(cat "$out" "$err")"
fi
if command -v rg >/dev/null; then
    expect addon_create 0 "portable.json" create hello --command rg --version
    expect addon_validate 0 "valid portable actions" validate hello
    expect addon_run 0 "ripgrep" run hello start
else
    expect addon_create 0 "portable.json" create hello --role files
    expect addon_validate 0 "valid portable actions" validate hello
    expect addon_run 0 "^xdg-open $HOME\$" run hello start --preview
fi
expect shipped_preview 0 "^xdg-open $HOME\$" run coding files --preview
verbs=$("$pc" --help 2>&1 | grep -oE '\{[a-z,-]+\}' | head -1 | tr -d '{}' | tr ',' '\n' |
        grep -vxE 'status|open|plan|install|list|run|create|validate|remove-core' | tr '\n' ' ')
if [ -n "$verbs" ]; then
    row addon_install "not tested" "this build has more commands ($verbs); the matrix does not exercise them yet"
else
    row addon_install "pending integration" "add-on install is built on the add-ons branch"
fi

# ── removal ──────────────────────────────────────────────────────────────────
expect remove_preview 0 "Would remove $core" remove-core --preview
before=$(find "$HOME" /tmp -xdev 2>/dev/null | grep -v "^$core" | grep -v "^$out\$" | grep -v "^$err\$" | sort)
run remove-core
after=$(find "$HOME" /tmp -xdev 2>/dev/null | grep -v "^$out\$" | grep -v "^$err\$" | sort)
if [ $rc = 0 ] && [ ! -e "$core" ] && [ "$before" = "$after" ] && [ -f "$HOME/.config/prime/addons.d/hello/portable.json" ] \
        && { [ -z "$EXPECT_FAMILY" ] || command -v rg >/dev/null; }; then
    row remove_core pass "folder gone; personal add-on${EXPECT_FAMILY:+ and installed ripgrep} kept; nothing else changed in HOME or /tmp"
else
    row remove_core fail "exit $rc: $(cat "$out" "$err") | diff: $(diff <(echo "$before") <(echo "$after") | head -5)"
fi
# Everything Core created in HOME is the personal add-on the user asked for.
leftover=$(find "$HOME" -xdev -newer "$HOME/.matrix-start" ! -type d 2>/dev/null | grep -v "/.config/prime/addons.d/hello/" | grep -v "/Documents" || true)
if [ -z "$leftover" ]; then
    row remove_leftovers pass "only ~/.config/prime/addons.d/hello remains"
else
    row remove_leftovers fail "$leftover"
fi
