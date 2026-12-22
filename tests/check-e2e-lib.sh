#!/usr/bin/env bash
# tests/check-e2e-lib.sh — the desktop test suite (tests/e2e) without a desktop:
#  · optional components (the Whiteboard add-on) are read as absent, switched off
#    or enabled, and each state is asserted correctly: enabled must work, switched
#    off must be inactive with no shortcut or menu entry, absent is a SKIP
#  · the suite's evidence goes to ~/.local/state/prime/test-results (or
#    $PRIME_TEST_RESULTS), never into the checkout, so a run leaves
#    `git status --porcelain` empty
# Fixture homes, a stand-in systemctl and a throwaway Git copy: nothing on this
# computer is read or changed.
#   bash tests/check-e2e-lib.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; E="$REPO/tests/e2e"; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -8; fail=$((fail+1)); fi; }

# a stand-in for `systemctl --user`: answers from $T/unit.<verb>, else "not found"
mkdir -p "$T/fake"
cat > "$T/fake/fake-systemctl" <<'SH'
#!/bin/bash
f="$UNITS/$1"; [ -f "$f" ] || { echo "Failed to connect to bus" >&2; exit 1; }
cat "$f"; [ "$(cat "$f")" = enabled ] || [ "$(cat "$f")" = active ]
SH
chmod +x "$T/fake/fake-systemctl"

# fixture home: H=<dir>; unit=<is-enabled answer|"">; active=<is-active answer|"">
home() { # home NAME ENABLED ACTIVE [unitfile]
  H="$T/$1"; rm -rf "$H"; mkdir -p "$H/units" "$H/.config/hypr" "$H/.config/prime"
  [ -n "$2" ] && echo "$2" > "$H/units/is-enabled"
  [ -n "$3" ] && echo "$3" > "$H/units/is-active"
  [ "${4:-}" = unitfile ] && { mkdir -p "$H/.config/systemd/user"; : > "$H/.config/systemd/user/prime-whiteboard.service"; }
  printf 'bindd = SUPER, space, Spotlight, exec, prime-spotlight\n' > "$H/.config/hypr/bindings.conf"
  printf '{"sections": [{"items": [{"id": "prime.settings", "label": "Settings"}]}]}\n' > "$H/.config/prime/menu.json"
}
lib() { # lib 'commands' — the library, sourced in the fixture home
  env -i PATH="/usr/bin:/bin" HOME="$H" UNITS="$H/units" E2E_SYSTEMCTL="$T/fake/fake-systemctl" \
    XDG_STATE_HOME="$H/.local/state" bash -c ". '$E/lib/common.sh'; $1" 2>&1
}
state() { lib 'optional_state whiteboard'; }
check() { lib 'optional_check whiteboard' > "$T/check"; cat "$T/check"; }
lines() { grep -c . "$T/check"; }

# ── state ──────────────────────────────────────────────────────────────────────
home absent "" ""
ck "nothing installed and no unit: absent" "[ \"\$(state)\" = absent ]"
home off disabled inactive unitfile
ck "unit file present and disabled: switched off" "[ \"\$(state)\" = disabled ]"
home masked masked inactive unitfile
ck "masked: switched off" "[ \"\$(state)\" = disabled ]"
home files "" "" unitfile
ck "its files are here but the user manager can't be asked: switched off, never assumed on" "[ \"\$(state)\" = disabled ]"
home linked linked inactive unitfile
ck "unit file only linked in, nothing starts it: switched off" "[ \"\$(state)\" = disabled ]"
home on enabled active unitfile
ck "enabled: enabled" "[ \"\$(state)\" = enabled ]"
home unknown "" ""
ck "an unknown component is absent and says so" "[ \"\$(lib 'optional_state nosuch')\" = absent ] && lib 'optional_check nosuch' | grep -q '^FAIL'"

# ── what each state asserts ────────────────────────────────────────────────────
home absent "" ""
ck "absent: one SKIP line with the reason" "check | grep -qP '^SKIP\twhiteboard is not installed here' && [ \$(lines) = 1 ]"
home on enabled active unitfile
ck "enabled and running: PASS" "check | grep -qP '^PASS\twhiteboard is enabled' && ! grep -q '^FAIL' '$T/check'"
home broken enabled failed unitfile
ck "enabled but its service isn't running: FAIL, names the state" "check | grep -qP '^FAIL\twhiteboard is enabled but prime-whiteboard.service is failed'"
home off disabled inactive unitfile
ck "switched off, inactive, no shortcut or menu entry: PASS twice, no FAIL" \
   "check >/dev/null; [ \$(grep -c '^PASS' '$T/check') = 2 ] && ! grep -q '^FAIL' '$T/check' && ! grep -q '^SKIP' '$T/check'"
home off disabled active unitfile
ck "switched off but still running: FAIL" "check | grep -qP '^FAIL\twhiteboard is switched off but prime-whiteboard.service is still running'"
home off disabled inactive unitfile; echo 'bind = SUPER, B, exec, prime-board --open' >> "$H/.config/hypr/bindings.conf"
ck "switched off but a shortcut still opens it: FAIL, names the file" "check | grep -P '^FAIL\t.*shortcut or menu entry' | grep -q 'bindings.conf'"
home off disabled inactive unitfile; echo '# bind = SUPER, B, exec, prime-board' >> "$H/.config/hypr/bindings.conf"
ck "a commented-out shortcut doesn't count" "! check | grep -q '^FAIL'"
home off disabled inactive unitfile; mkdir -p "$H/.config/prime/addons.d/my-desktop"; echo 'bind = SUPER, W, exec, ~/bin/whiteboard' > "$H/.config/prime/addons.d/my-desktop/hypr.conf"
ck "a personal add-on's shortcut counts too" "check | grep -P '^FAIL' | grep -q 'my-desktop/hypr.conf'"
home off disabled inactive unitfile; echo '{"sections": [{"items": [{"id": "prime.board", "label": "Whiteboard"}]}]}' > "$H/.config/prime/menu.json"
ck "switched off but still in the menu: FAIL" "check | grep -P '^FAIL' | grep -q 'menu.json'"
home off disabled inactive unitfile; printf '{\n  "_comment": "notes that mention the Whiteboard",\n  "sections": [{"items": [{"id": "prime.settings", "label": "Settings"}]}]\n}\n' > "$H/.config/prime/menu.json"
ck "switched off and only a _comment mentions it: no FAIL" "! check | grep -qP '^FAIL'"
ck "the library never starts, enables or restarts anything" \
   "! grep -nE '(enable|start|restart|unmask)[[:space:]]' '$E/lib/common.sh' | grep -v '^[0-9]*:#' | grep -vE 'never starts|is-enabled'"

# ── the layers use it ──────────────────────────────────────────────────────────
for f in structural contracts journeys; do
  ck "$f.sh reads the Whiteboard's state from the library" "grep -q 'optional_state whiteboard\\|optional_check whiteboard' '$E/$f.sh'"
done
ck "structural.sh: no Whiteboard check passes silently when it isn't enabled (SKIP instead)" \
   "! grep -nE 'report PASS [a-z.-]+ \"[^\"]*n/a \\(personal add-on' '$E/structural.sh'"
ck "nothing in the suite re-enables Whiteboard" "! grep -rnE 'systemctl[^|]*(enable|start)[^|]*whiteboard' '$E'"

# ── results go outside the checkout ────────────────────────────────────────────
home res "" ""
ck "default: \$XDG_STATE_HOME/prime/test-results/<timestamp>/<layer>" \
   "d=\$(lib 'e2e_results_dir structural') && [[ \$d == '$H'/.local/state/prime/test-results/2*/structural ]] && [ -d \"\$d\" ]"
ck "PRIME_TEST_RESULTS chooses the run folder" \
   "d=\$(lib 'PRIME_TEST_RESULTS=$T/chosen e2e_results_dir contracts') && [ \"\$d\" = '$T/chosen/contracts' ] && [ -d '$T/chosen/contracts' ]"
ck "a results folder inside the checkout is refused" \
   "! lib 'PRIME_TEST_RESULTS=$E/results e2e_results_dir journeys' >/dev/null && [ ! -e '$E/results/journeys' ] \
    && lib 'PRIME_TEST_RESULTS=$E/results e2e_results_dir journeys' | grep -q 'refusing'"
ck "no layer, run-all or VM runner writes into the tree any more" \
   "! grep -nE '(HERE|SELF)/results|VM_DIR/(vm-results|vm-suite.log|provision.log)|tests/e2e/results\"' '$E'/*.sh '$REPO/tests/vm/run-suite.sh' '$REPO/tests/vm/provision-vm.sh'"
ck "the CI VM disk goes to the cache, not the checkout" "! grep -n 'ROOT/.vm' '$REPO/tools/vm-boot.sh'"

# a run in a throwaway Git copy: the real run-all.sh and structural.sh (with
# stand-ins so nothing reaches a desktop); contracts and journeys replaced by
# small layers that write evidence the same way
C="$T/clone"; mkdir -p "$C/tests"; cp -R "$E" "$C/tests/e2e"
cat > "$C/tests/e2e/contracts.sh" <<'SH'
#!/usr/bin/env bash
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SELF/lib/common.sh"
RESULTS="$(e2e_results_dir contracts)" || exit 2
echo evidence > "$RESULTS/notify-prime.log"
SH
cp "$C/tests/e2e/contracts.sh" "$C/tests/e2e/journeys.sh"; sed -i 's/contracts)/journeys)/; s/notify-prime.log/summary.json/' "$C/tests/e2e/journeys.sh"
for t in systemctl hyprctl grim curl notify-send google-chrome-stable chromium; do printf '#!/bin/sh\nexit 1\n' > "$T/fake/$t"; chmod +x "$T/fake/$t"; done
git -C "$C" init -q && git -C "$C" -c user.name=t -c user.email=t@t add -A && git -C "$C" -c user.name=t -c user.email=t@t commit -qm fixture
CH="$T/clonehome"; mkdir -p "$CH" "$T/run"
run_suite() {
  env -i PATH="$T/fake:/usr/bin:/bin" HOME="$CH" XDG_RUNTIME_DIR="$T/run" XDG_STATE_HOME="$CH/.local/state" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$T/run/no-bus" HYPRLAND_INSTANCE_SIGNATURE= "$@" \
    timeout 120 bash "$C/tests/e2e/run-all.sh" --fast </dev/null > "$T/run.log" 2>&1
}
run_suite
R="$(ls -d "$CH"/.local/state/prime/test-results/* 2>/dev/null | head -1)"
ck "a run writes its evidence under ~/.local/state/prime/test-results" \
   "[ -s '$R/structural/run.log' ] && [ -s '$R/contracts/notify-prime.log' ] && [ -s '$R/run-all/structural.log' ]"
ck "and leaves git status --porcelain empty" "[ -z \"\$(git -C '$C' status --porcelain)\" ]"
ck "the structural layer reports the absent Whiteboard as SKIP, not PASS" "grep -qE '^SKIP \\| services.whiteboard' '$R/structural/run.log'"
run_suite PRIME_TEST_RESULTS="$C/tests/e2e/results"
ck "pointed inside the checkout, it refuses and the tree stays clean" \
   "grep -q refusing '$T/run.log' && [ -z \"\$(git -C '$C' status --porcelain)\" ]"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
