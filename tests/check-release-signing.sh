#!/usr/bin/env bash
# tests/check-release-signing.sh — on the stable channel an update is installed only
# when it is a v* tag signed by a release key the INSTALLED copy already trusts.
# Builds a throwaway "GitHub" repo and an installed copy, then tries forgeries.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; V="$REPO/layer/bin/prime-release-verify"; fail=0
T="$(mktemp -d)"; trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1; rm -rf "$T"' EXIT
ck() { if eval "$2" >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -4; fail=$((fail+1)); fi; }
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 GNUPGHOME="$T/gpg"
mkdir -m 700 "$T/gpg"
git config --global user.name t; git config --global user.email t@t; git config --global init.defaultBranch stable
for who in good evil; do gpg --batch --quiet --passphrase '' --quick-generate-key "$who <$who@test.invalid>" ed25519 sign never; done
fpr() { gpg --list-keys --with-colons "$1" | awk -F: '/^fpr:/ {print $10; exit}'; }
pub() { gpg --export --armor "$(fpr "$1")"; }
stag() { git -C "$T/up" -c gpg.format=openpgp tag -s -u "$(fpr "$1")" "$2" -m "$2"; }
commit() { echo "$1" > "$T/up/file"; git -C "$T/up" add -A; git -C "$T/up" commit -qm "$1"; }
KEYS=layer/system/release/release-keys.asc

git init -q "$T/up"; mkdir -p "$T/up/layer/system/release"
pub good > "$T/up/$KEYS"
commit v1; stag good v1
git clone -q "$T/up" "$T/inst"                      # the installed computer, on stable
fetch() { git -C "$T/inst" fetch -q --tags; }
target() { git -C "$T/inst" rev-parse '@{upstream}'; }
# the person's own keyring trusts the evil key too: it must not matter
export GNUPGHOME="$T/gpg"

cat > "$T/up/install.sh" <<'EOF'
set -eu
case "$1" in --graphical) ;; *) exit 2 ;; esac
test -x "$SUDO_ASKPASS"
p="$XDG_STATE_HOME/install.progress"
if [ ! -e "$p" ]; then
    echo "graphical $(git rev-parse HEAD)" > "$p"
    exit 1
fi
for i in {1..8}; do echo "[$i/8] setup"; done
echo complete >> "$p"
EOF
cp "$REPO/Install Prime Linux" "$T/up/"
mkdir -p "$T/up/layer/bin"
cp "$V" "$T/up/layer/bin/"
chmod +x "$T/up/install.sh"
commit v2; stag good v2; fetch
beta="$REPO/tools/check-beta.sh"
base="$(git -C "$T/inst" rev-parse HEAD)"
git -C "$T/inst" update-ref refs/remotes/origin/stable "$base"
ck "a signed graphical candidate advances the trusted release" "bash $beta $T/inst $base v2"
git -C "$T/inst" tag -a v2-unsigned v2^{} -m unsigned
ck "another signed tag on the commit cannot vouch for this one" "! bash $beta $T/inst $base v2-unsigned"
ck "a signed tag must name the requested commit" "! bash $V $T/inst $base v2"
ck "the current release cannot be promoted as its own upgrade" "! bash $beta $T/inst $base v1"
git -C "$T/inst" update-ref refs/remotes/origin/stable "$(git -C "$T/up" rev-parse HEAD)"
ck "a stale base blocks promotion" "! bash $beta $T/inst $base v2"
ck "graphical setup verifies, resumes and protects existing files" "python3 $REPO/tests/check-graphical-install.py $T trusted"
ck "a release signed by the trusted key is accepted"     "bash $V $T/inst \$(target)"
commit v3; fetch
ck "graphical setup rejects an unsigned download" "python3 $REPO/tests/check-graphical-install.py $T refused"
ck "an untagged commit pushed to stable is refused"      "! bash $V $T/inst \$(target)"
stag evil v3; fetch
ck "a tag signed by another key is refused (even one in your own keyring)" "! bash $V $T/inst \$(target)"
commit v4; git -C "$T/up" tag v4 -m unsigned; fetch
ck "an unsigned (annotated) tag is refused"              "! bash $V $T/inst \$(target)"
# the attacker ships their own key in the update itself: the INSTALLED file decides
pub evil > "$T/up/$KEYS"; commit v5; stag evil v5; fetch
ck "graphical setup rejects a self-signed replacement" "python3 $REPO/tests/check-graphical-install.py $T refused"
ck "an update that brings its own key is still refused"  "! bash $V $T/inst \$(target)"
git -C "$T/inst" merge -q --ff-only "v2^{commit}"
ck "after a good update the computer still trusts only the old key" \
   "diff <(pub good) $T/inst/$KEYS"
git -C "$T/inst" update-ref refs/remotes/origin/stable "$base"
ck "a candidate cannot approve its own replacement key" "! bash $beta $T/inst $base v5"
# the lost-key form, for the first release after the only key was lost
lost="--lost-key=$(fpr good)"
ck "a lost key: its replacement passes only when the lost key is named" "bash $beta $T/inst $base v5 $lost"
ck "…and it says that computers must be moved by hand" "[ \$(bash $beta $T/inst $base v5 $lost 2>&1 | grep -c 'moved by hand') = 2 ]"
ck "…not with a key the stable release doesn't have" "! bash $beta $T/inst $base v5 --lost-key=$(fpr evil)"
ck "…nor with a malformed one or anything else" "! bash $beta $T/inst $base v5 --lost-key= && ! bash $beta $T/inst $base v5 $lost more"
ck "…not when the candidate still trusts the lost key" "! bash $beta $T/inst $base v2 $lost"
git -C "$T/inst" tag -a v5-unsigned v5^{} -m unsigned
ck "…the candidate's own key must still verify it" "! bash $beta $T/inst $base v5-unsigned $lost"
git -C "$T/inst" update-ref refs/remotes/origin/stable "$(git -C "$T/up" rev-parse HEAD)"
ck "…and it must still move stable forward" "! bash $beta $T/inst $(git -C "$T/up" rev-parse HEAD) v5 $lost"
git -C "$T/inst" update-ref refs/remotes/origin/stable "$base"
stag good v5-old; fetch
ck "a new installation must also trust the signed release" "! bash $beta $T/inst $base v5-old"
pub good > "$T/up/$KEYS"
printf '#!/bin/sh\nexit 0\n' > "$T/up/install.sh"
commit v6; stag good v6; fetch
ck "a signed command-line installer cannot pass graphical delivery" "! bash $beta $T/inst $base v6"
commit v7; stag evil v7; fetch
git -C "$T/inst" switch -q -c main
ck "other channels (main, edge) follow the branch unsigned" "bash $V $T/inst \$(git -C $T/inst rev-parse origin/stable) | grep -q 'not checked'"
ck "…unless PRIME_REQUIRE_SIGNED=1"                      "! PRIME_REQUIRE_SIGNED=1 bash $V $T/inst \$(git -C $T/inst rev-parse origin/stable)"
git -C "$T/inst" switch -q -c stable-managed
ck "managed stable also rejects an untrusted release" "! bash $V $T/inst \$(git -C $T/inst rev-parse origin/stable)"
ck "managed stable accepts its signed release" "bash $V $T/inst HEAD | grep -q verified"
: > "$T/inst/$KEYS"
ck "managed stable refuses an empty trust file" "! bash $V $T/inst HEAD"
git -C "$T/inst" switch -q stable; : > "$T/inst/$KEYS"
ck "empty trust file refuses stable updates"           "! bash $V $T/inst \$(target)"
ck "missing trust file refuses required signatures"    "! PRIME_RELEASE_KEYS=$T/missing bash $V $T/inst \$(target)"
printf -- '-----BEGIN PGP PUBLIC KEY BLOCK-----\nnope\n' > "$T/inst/$KEYS"
ck "a damaged key file refuses, never allows"            "! bash $V $T/inst \$(target)"
# tools/release-sign.sh itself: tests/check-signing-governance.sh
ck "the shipped key file contains a public key"         "grep -q 'BEGIN PGP PUBLIC KEY BLOCK' $REPO/$KEYS"
current="$(gpg --show-keys --with-colons "$REPO/$KEYS" | awk -F: '$1 == "pub" {p=1} $1 == "fpr" && p {print $10; p=0}')"
ck "it holds exactly one release key"                    "[ \$(wc -w <<<'$current') = 1 ]"
ck "no stand-in for a fingerprint is left"               "! git -C $REPO grep -n 'KEY2F''PR'"
# every full fingerprint in FILE, except in a paragraph (or right after one) about the previous key
printed() { awk 'BEGIN {RS=""} {old = /[Pp]revious (release )?key/; if (!old && !was) print; was = old}' "$REPO/$1" |
            grep -oE '([0-9A-F]{4} *){9}[0-9A-F]{4}' | tr -d ' ' | sort -u; }
notes="$(cd "$REPO" && printf '%s\n' docs/releases/v*.md | sed 's/\.md$//; s/-rc/~rc/' | sort -V | tail -1 | sed 's/~rc/-rc/').md"
for f in README.md SECURITY.md docs/INSTALL.md docs/USER-GUIDE.md layer/system/release/README.md "$notes"; do
    ck "$f prints that key's fingerprint as the current one" "printed $f; [ \"\$(printed $f)\" = '$current' ]"
done
ck "nothing extra to install (no SSH server, no new package)" "! grep -qxE 'openssh|gnupg' $REPO/os/arch/packages.txt"
ck "prime-update checks before it moves"                 "grep -q 'prime-release-verify' $REPO/layer/bin/prime-update && ! grep -q 'pull --ff-only' $REPO/layer/bin/prime-update"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
