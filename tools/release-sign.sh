#!/usr/bin/env bash
# tools/release-sign.sh — make Prime's release key, and sign a release tag with it.
# Signing is for Sean, in person, in a terminal he opened. AI agents and scripts
# prepare and verify releases; they never run the two signing forms below.
#
#   tools/release-sign.sh --new-key            make a signing key in your GnuPG keyring
#                                              (ed25519, asks for a passphrase) and put its
#                                              public half in layer/system/release/release-keys.asc
#   tools/release-sign.sh v2026.10.0           sign that tag on HEAD (creates it, with the
#                                              CHANGELOG notes), then check it like computers will
#   tools/release-sign.sh --verify v2026.10.0  check a tag exactly as installed computers do
#                                              (signs nothing; anyone may run it)
#
# Signing needs a real terminal, a typed sentence and the key's passphrase, typed in
# GnuPG's own window every time. This script has no option, variable or file for the
# passphrase, and refuses a key that has none. docs/RELEASE.md → "Who signs" says
# what this can and can't stop, and how to back up, replace or recover the key.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
KEYS=layer/system/release/release-keys.asc
UID_="${PRIME_RELEASE_UID:-Prime Linux release key <release@prime-linux.invalid>}"
keyid() { gpg --list-secret-keys --with-colons "$UID_" 2>/dev/null | awk -F: '/^fpr:/ {print $10; exit}'; }
refuse() { echo "refused: $1" >&2; echo "Nothing was signed. Signing is done by Sean in person: docs/RELEASE.md → Who signs." >&2; exit 4; }

# Runs before the keyring is touched. A program can fake a terminal, so this stops
# accidents and well-behaved agents; the passphrase is what stops the rest.
person_only() { # person_only SENTENCE WHAT — a person at a terminal types SENTENCE
    local v typed=""
    for v in CI CLAUDECODE CODEX_SANDBOX CURSOR_AGENT GEMINI_CLI; do
        [ -z "${!v:-}" ] || refuse "this was started by an AI agent or automation ($v is set)"
    done
    [ -t 0 ] && [ -t 1 ] && [ -t 2 ] || refuse "this isn't an interactive terminal"
    printf '%s\n\nTo go ahead, type exactly:  %s\n> ' "$2" "$1"
    IFS= read -r typed || true
    [ "$typed" = "$1" ] || refuse "what was typed doesn't match"
    GPG_TTY="$(tty)"; export GPG_TTY
}
# Every key part must have a passphrase, and gpg-agent must forget it, so that a
# passphrase typed a few minutes ago can't sign anything else.
lock_key() { # lock_key FINGERPRINT
    local grip grips info
    grips="$(gpg --list-secret-keys --with-keygrip --with-colons "$1" | awk -F: '$1 == "grp" {print $10}')"
    [ -n "$grips" ] || refuse "the key's protection couldn't be checked"
    for grip in $grips; do
        info="$(gpg-connect-agent "keyinfo $grip" /bye 2>/dev/null)" || refuse "gpg-agent couldn't be reached"
        # S KEYINFO grip type serial idstr cached protection …  (P: passphrase, type T: smart card)
        awk '$2 == "KEYINFO" && ($4 == "T" || $8 == "P") {ok = 1} END {exit !ok}' <<<"$info" \
            || refuse "the release key has no passphrase; give it one first (gpg --edit-key, then passwd)"
        grep -q '^OK' < <(gpg-connect-agent "clear_passphrase --mode=normal $grip" /bye 2>/dev/null) \
            || refuse "gpg-agent couldn't be told to forget the passphrase"
    done
}

case "${1:-}" in
  --new-key)
    [ $# = 1 ] || refuse "--new-key takes nothing else"
    person_only "make a new release key" "This makes a new release key and adds it to $KEYS."
    [ -n "$(keyid)" ] && { echo "a key for \"$UID_\" already exists ($(keyid)) — not making another" >&2; exit 1; }
    gpg --pinentry-mode ask --quick-generate-key "$UID_" ed25519 sign 5y
    gpg --export --armor "$(keyid)" >> "$KEYS"
    echo "Fingerprint: $(keyid)  — publish it in the README and the release notes."
    echo "Added to $KEYS. Back the key up now: docs/RELEASE.md → Back up the key." ;;
  --verify)
    t="${2:?which tag?}"; c="$(git rev-parse "$t^{commit}")"
    PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$KEYS" layer/bin/prime-release-verify . "$c" "$t" ;;
  v*)
    [ $# = 1 ] || refuse "give one tag and nothing else"
    commit="$(git rev-parse --verify HEAD)"
    person_only "sign $1 ${commit:0:12}" "This signs $1 on commit
  $commit
  $(git log -1 --format='%ad  %s' --date=short "$commit")
with Prime's release key. Every computer on the stable channel trusts that signature."
    key="$(keyid)"
    [ -n "$key" ] || { echo "no release key in your keyring — docs/RELEASE.md → If the key is lost or stolen" >&2; exit 1; }
    lock_key "$key"
    notes=""
    if [ -f CHANGELOG.md ]; then
        notes="$(awk -v tag="$1" '$1 == "##" && $2 ~ /^v/ { active = ($2 == tag) } active' CHANGELOG.md)"
    fi
    # --pinentry-mode ask: a passphrase-file or loopback line in gpg.conf is ignored
    ask="$(mktemp)"; trap 'rm -f "$ask"' EXIT
    printf '#!/bin/sh\nexec gpg --pinentry-mode ask "$@"\n' > "$ask"; chmod 700 "$ask"
    # --cleanup=whitespace: the default strips "#" lines, i.e. the changelog's ### headings
    git -c gpg.format=openpgp -c gpg.program="$ask" tag -s --cleanup=whitespace -u "$key" -m "${notes:-Prime Linux $1}" "$1" "$commit"
    lock_key "$key"
    PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$KEYS" layer/bin/prime-release-verify . "$commit" "$1"
    echo "Signed $1 locally. Run the delivery checks in docs/RELEASE.md before promotion." ;;
  *) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
