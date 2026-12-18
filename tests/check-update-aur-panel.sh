#!/usr/bin/env bash
# tests/check-update-aur-panel.sh — "Update everything" from the bar runs in the
# Prime window with no keyboard attached (stdin is /dev/null). paru's own
# "Proceed with installation? [Y/n]" then reads nothing and gives up, so the
# community apps never update and the bar's count never goes down. The answer
# given in the Prime picker must be passed on (--noconfirm), and sudo must ask
# in a Prime box (-A). In a terminal nothing changes: paru still asks there.
set -u
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }

# the AUR step, exactly as shipped
sed -n '/step "Community apps"/,/step "App Store apps"/p' layer/bin/prime-update | sed '$d' > "$T/step.sh"
ck "found the community-apps step" "grep -q 'paru -Sua' $T/step.sh"

mkdir -p "$T/bin"
cat > "$T/bin/paru" <<FAKE
#!/usr/bin/env bash
case "\$1" in
  -Qua) echo "smbmap 1.10.4-1 -> 1.10.8-1"; exit 0 ;;
esac
printf '%s\n' "\$@" > "$T/args"
# like real paru: without --noconfirm it asks, and an empty stdin means "no"
for a in "\$@"; do [ "\$a" = --noconfirm ] && { echo installed > "$T/result"; exit 0; }; done
read -r answer || { echo aborted > "$T/result"; exit 1; }
echo installed > "$T/result"
FAKE
chmod +x "$T/bin/paru"

run() {   # run <PRIME_PANEL value>
    rm -f "$T/args" "$T/result"
    env LAYER="$PWD/layer" PATH="$T/bin:$PATH" PRIME_PANEL="$1" bash -c '
        step() { :; }; ok() { :; }; note() { :; }; warn() { echo "WARN $*"; }
        confirm() { return 0; }
        . "$0"' "$T/step.sh" > "$T/out" 2>&1 </dev/null
}

run 1
ck "Prime window: community apps install"         "grep -qx installed $T/result"
ck "Prime window: passes --noconfirm"             "grep -qx -- --noconfirm $T/args"
ck "Prime window: sudo asks in a Prime box (-A)"  "grep -qx -- --sudoflags=-A $T/args"
ck "Prime window: no 'didn't update' warning"     "! grep -q WARN $T/out"

run ""
ck "terminal: paru still asks (no --noconfirm)"   "! grep -qx -- --noconfirm $T/args"
ck "terminal: no -A for sudo"                     "! grep -qx -- --sudoflags=-A $T/args"

[ $fail = 0 ] || sed 's/^/      | /' "$T/out" | tail -20
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
