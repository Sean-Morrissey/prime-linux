#!/usr/bin/env bash
# D65 regression: the pack suite must never change the developer's real git identity.
#
# Safe on a real desktop. Everything runs against a fake HOME in a temp folder; the real
# ~/.gitconfig is only read (hashed) to prove it didn't change.
#
#   1. check-packs.sh refuses to start outside a container or a declared throwaway account,
#      and touches nothing in the (fake) home when it refuses.
#   2. Its isolation block sends `git config --global` to a temp file, scrubs inherited git
#      overrides, and leaves a sentinel global config unchanged on success, on error, and
#      when interrupted, and removes its temp folder each time.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PACKS="$REPO/tests/check-packs.sh"
CODING="$REPO/layer/addons/coding/bin/prime-coding"
fail=0
ck() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
sum() { if [ -e "$1" ]; then sha256sum "$1" | cut -d' ' -f1; else echo absent; fi; }

REAL_GLOBAL="$(sum "$HOME/.gitconfig")"; REAL_XDG="$(sum "${XDG_CONFIG_HOME:-$HOME/.config}/git/config")"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# A fake home with a sentinel identity in both places git reads a global config from.
fake_home() {
    local h="$WORK/home-$1"; mkdir -p "$h/.config/git"
    printf '[user]\n\tname = Sentinel Owner\n\temail = sentinel@owner.invalid\n' > "$h/.gitconfig"
    printf '[user]\n\tsigningkey = SENTINEL\n' > "$h/.config/git/config"
    echo "$h"
}
same_sentinel() { [ "$(sum "$1/.gitconfig")" = "$2" ] && [ "$(sum "$1/.config/git/config")" = "$3" ]; }

echo "== the suite refuses to run in a real account"
H="$(fake_home refuse)"; G="$(sum "$H/.gitconfig")"; X="$(sum "$H/.config/git/config")"
# shellcheck disable=SC2034  # read inside the ck string below
before="$(find "$H" | sort)"
out="$(env -u PRIME_TEST_THROWAWAY_ACCOUNT HOME="$H" XDG_CONFIG_HOME="$H/.config" \
       PRIME_TEST_CONTAINER_MARKERS="$WORK/no-such-marker" bash "$PACKS" 2>&1)"; rc=$?
ck "refuses with exit 2"                      "[ $rc = 2 ]"
ck "says why, and how to run it properly"     "grep -q 'packs-in-container.sh' <<<\"\$out\""
ck "sentinel unchanged"                       "same_sentinel '$H' '$G' '$X'"
ck "nothing created in the home"              "[ \"\$(find '$H' | sort)\" = \"\$before\" ]"

# The isolation block, exactly as check-packs.sh runs it.
BLOCK="$WORK/isolate.sh"
sed -n '/^# >>> git isolation/,/^# <<< git isolation/p' "$PACKS" > "$BLOCK"
ck "check-packs.sh has the isolation block"   "grep -q GIT_CONFIG_GLOBAL '$BLOCK'"

# run_case NAME BODY → runs BODY after the isolation block, as check-packs would, in a fake
# home with hostile inherited git overrides. Prints the temp dir it used on line 1.
run_case() {
    local h="$1"; shift
    exec env HOME="$h" XDG_CONFIG_HOME="$h/.config" PRIME_NONINTERACTIVE=1 \
        PRIME_GIT_NAME="Alex Example" PRIME_GIT_EMAIL="alex@example.com" \
        GIT_CONFIG_GLOBAL="$h/.gitconfig" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.email \
        GIT_CONFIG_VALUE_0=leak@inherited.invalid GIT_CONFIG_PARAMETERS="'user.name'='Leak'" \
        GIT_DIR="$h" GIT_WORK_TREE="$h" \
        bash -c '. "$1"; echo "TMP=$PRIME_TEST_GIT_DIR"; shift; eval "$*"' _ "$BLOCK" "$@"
}

echo "== success: coding pack sets the identity in the isolated file only"
H="$(fake_home ok)"; G="$(sum "$H/.gitconfig")"; X="$(sum "$H/.config/git/config")"
# shellcheck disable=SC2016  # the body runs later, inside the isolated shell
out="$(run_case "$H" '"'"$CODING"'" git >/dev/null; echo "EMAIL=$(git config --global user.email)"; echo "SEEN=$(git config user.email)"')"; rc=$?
tmp="$(sed -n 's/^TMP=//p' <<<"$out")"
ck "identity step ran"                        "[ $rc = 0 ]"
ck "isolated global has the test identity"    "grep -qx 'EMAIL=alex@example.com' <<<\"\$out\""
ck "inherited overrides scrubbed"             "! grep -q 'leak@inherited.invalid' <<<\"\$out\""
ck "sentinel unchanged"                       "same_sentinel '$H' '$G' '$X'"
ck "temp folder removed"                      "[ -n '$tmp' ] && [ ! -e '$tmp' ]"

echo "== error: a failing step still leaves the sentinel alone"
H="$(fake_home err)"; G="$(sum "$H/.gitconfig")"; X="$(sum "$H/.config/git/config")"
out="$(run_case "$H" '"'"$CODING"'" git >/dev/null; false')"; rc=$?
tmp="$(sed -n 's/^TMP=//p' <<<"$out")"
ck "error propagates"                         "[ $rc != 0 ]"
ck "sentinel unchanged"                       "same_sentinel '$H' '$G' '$X'"
ck "temp folder removed"                      "[ -n '$tmp' ] && [ ! -e '$tmp' ]"

echo "== interrupted: stopping mid-run leaves the sentinel alone"
# (A backgrounded non-interactive shell ignores SIGINT, so TERM and HUP stand in for Ctrl+C.)
for sig in TERM HUP; do
    H="$(fake_home "$sig")"; G="$(sum "$H/.gitconfig")"; X="$(sum "$H/.config/git/config")"
    run_case "$H" '"'"$CODING"'" git >/dev/null; sleep 30 & wait $!' > "$WORK/$sig.out" 2>&1 &
    pid=$!
    for _ in $(seq 50); do grep -q '^TMP=' "$WORK/$sig.out" 2>/dev/null && break; sleep 0.1; done
    sleep 0.5; kill -s "$sig" "$pid"; wait "$pid" 2>/dev/null
    tmp="$(sed -n 's/^TMP=//p' "$WORK/$sig.out")"
    ck "$sig: sentinel unchanged"             "same_sentinel '$H' '$G' '$X'"
    ck "$sig: temp folder removed"            "[ -n '$tmp' ] && [ ! -e '$tmp' ]"
done

echo "== the real account"
ck "real ~/.gitconfig unchanged"              "[ \"\$(sum \"\$HOME/.gitconfig\")\" = '$REAL_GLOBAL' ]"
ck "real XDG git config unchanged"            "[ \"\$(sum \"\${XDG_CONFIG_HOME:-\$HOME/.config}/git/config\")\" = '$REAL_XDG' ]"

echo; [ $fail = 0 ] && echo "test isolation: all passed" || echo "test isolation: $fail failed"
[ $fail = 0 ]
