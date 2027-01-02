#!/usr/bin/env bash
# tests/check-key-move.sh — moving an installed computer to a new release key, by hand.
# The old key can't sign any more, so no update can bring the new one. The person
# compares the new fingerprint and runs `install.sh --trust-new-key=FINGERPRINT`:
#   * it works on stable and stable-managed, keeps the channel, the update address and
#     the person's files, and afterwards updates need the new key;
#   * every doubt refuses and changes nothing; the normal ways in still refuse, and
#     say where the steps are;
#   * the commands in docs/INSTALL.md and the release notes do it, word for word.
# Throwaway HOME, local repositories and disposable keys: old, new and evil.
#   bash tests/check-key-move.sh
set -u
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
T="$(mktemp -d)" && [ -n "$T" ] || exit 1
trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1; rm -rf "${T:?}"' EXIT
fail=0
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          | /' "$T/out" 2>/dev/null | tail -12; fail=$((fail+1)); fi; }
unset PRIME_ALLOW_DEVELOPMENT PRIME_ALLOW_DOWNGRADE PRIME_RELEASE_KEYS PRIME_REQUIRE_SIGNED PRIME_PANEL PRIME_UPDATE_PHASE2
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS
export HOME="$T/home" GNUPGHOME="$T/gpg" GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export XDG_RUNTIME_DIR="$T/run" PRIME_NO_PANEL=1 PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 GSETTINGS_BACKEND=memory
mkdir -p "$HOME/.config/prime" "$T/bin"; mkdir -m 700 "$T/gpg" "$T/run"
git config --global user.name t; git config --global user.email t@t; git config --global init.defaultBranch stable
for who in old new evil; do gpg --batch --quiet --passphrase '' --quick-generate-key "$who <$who@test.invalid>" ed25519 sign never; done
fpr() { gpg --list-keys --with-colons "$1@test.invalid" | awk -F: '/^fpr:/ {print $10; exit}'; }
OLD="$(fpr old)"; NEW="$(fpr new)"; EVIL="$(fpr evil)"
for c in systemctl notify-send; do printf '#!/bin/sh\nexit 0\n' > "$T/bin/$c"; done
# nothing here may install a package or become root
for c in pacman sudo; do printf '#!/bin/sh\necho %s >> "%s/system"\nexit 1\n' "$c" "$T" > "$T/bin/$c"; done
printf '#!/bin/bash\n[ "${1:-}" = -u ] && { echo 1000; exit; }; exec %s "$@"\n' "$(command -v id)" > "$T/bin/id"; chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH"

# "GitHub": the real installer, updater and signature check; stand-ins for the rest
UP="$T/up"; KEYS=layer/system/release/release-keys.asc; P="$HOME/.local/share/prime-linux"
git init -q "$UP"; mkdir -p "$UP/layer/bin" "$UP/layer/system/release" "$UP/layer/addons/_lib"
cp install.sh "$UP/"; cp layer/bin/prime-update layer/bin/prime-release-verify "$UP/layer/bin/"; cp layer/addons/_lib/detect.sh "$UP/layer/addons/_lib/"
for c in prime-addon prime-theme; do printf '#!/bin/sh\nexit 0\n' > "$UP/layer/bin/$c"; done
printf '#!/bin/sh\necho migrated >> "%s/migrated"\n' "$T" > "$UP/layer/bin/prime-migrate"; chmod +x "$UP/layer/bin/"*
day=1
keyfile() { local w k=(); for w in "$@"; do k+=("$(fpr "$w")"); done; gpg --export --armor "${k[@]}" > "$UP/$KEYS"; }
commit() { echo "$1" > "$UP/file"; git -C "$UP" add -A; day=$((day+1))
           GIT_AUTHOR_DATE="2026-10-$day 12:00" GIT_COMMITTER_DATE="2026-10-$day 12:00" git -C "$UP" commit -qm "$1"; }
stag() { git -C "$UP" -c gpg.format=openpgp tag -s -u "$(fpr "$1")" "$2" -m "$2"; }
keyfile old; commit v0; stag old v0; commit v1; stag old v1
keyfile new; echo new > "$UP/added"; commit v2; stag new v2

installed() { # installed <channel>: a computer on v1 that trusts the old key, with files of its own
    rm -rf "${T:?}/home" "${T:?}/migrated" "${T:?}/system"; mkdir -p "$HOME/.config/prime"
    git clone -q "$UP" "$P"; git -C "$P" checkout -q -B "$1" v1; git -C "$P" remote set-url origin "$UP"
    git -C "$P" config "branch.$1.remote" origin; git -C "$P" config "branch.$1.merge" "refs/heads/$1"
    echo mine > "$HOME/.config/prime/settings.json"; echo mine > "$HOME/letter"; touch "$HOME/.config/prime/install.conf"; }
src() { rm -rf "${T:?}/src"; git clone -q "$@" "$UP" "$T/src" 2>/dev/null; }
move() { env "${@:2}" bash "$T/src/install.sh" "$1" > "$T/out" 2>&1 </dev/null; }
state() { git -C "$P" rev-parse HEAD; git -C "$P" symbolic-ref HEAD; git -C "$P" config -l --local; git -C "$P" for-each-ref
          find "$HOME" -name .git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum; }
# refuses <name> <words it must say> <fingerprint option> [VAR=…]: fails, says so, changes nothing
refuses() { local rc before after; before="$(state)"; move "$3" "${@:4}"; rc=$?; after="$(state)"
            ck "$1" "[ $rc = 1 ] && grep -qF -- \"$2\" $T/out && grep -q 'Nothing was changed' $T/out && [ \"\$before\" = \"\$after\" ] && [ ! -e $T/migrated ] && [ ! -e $T/system ]"; }
at() { [ "$(git -C "$P" rev-parse HEAD)" = "$(git -C "$UP" rev-parse "$1^{commit}")" ]; }
update() { "$P/layer/bin/prime-update" --prime > "$T/out" 2>&1 </dev/null; }
trusts() { gpg --show-keys --with-colons "$P/$KEYS" | awk -F: '$1 == "fpr" {print $10}'; }

echo "refused, and nothing changes"
installed stable; src --branch v2
refuses "no fingerprint"                      "No fingerprint was given"        --trust-new-key
refuses "an empty fingerprint"                "No fingerprint was given"        --trust-new-key=
refuses "a short fingerprint"                 "not a complete key fingerprint"  "--trust-new-key=${NEW:24}"
refuses "a fingerprint with a wrong letter"   "not a complete key fingerprint"  "--trust-new-key=${NEW:0:39}G"
refuses "a fingerprint that is too long"      "not a complete key fingerprint"  "--trust-new-key=${NEW}0"
refuses "a key that isn't in the release's own key file" "does not contain a key" "--trust-new-key=$EVIL"
refuses "…the old key's fingerprint"          "does not contain a key"          "--trust-new-key=$OLD"
refuses "…also with every tester setting on"  "does not contain a key"          "--trust-new-key=$EVIL" PRIME_ALLOW_DEVELOPMENT=1 PRIME_RELEASE_KEYS="$T/src/$KEYS"
echo "# edited" >> "$P/install.sh"
refuses "Prime's own files were edited here"  "prime-update --set-aside"        "--trust-new-key=$NEW"
git -C "$P" checkout -q -- install.sh
git -C "$P" switch -qc main
refuses "a computer on the test channel"      "no key to change"                "--trust-new-key=$NEW"
git -C "$P" switch -q stable
src --branch v0
refuses "an older release"                    "is older than the Prime on this computer" "--trust-new-key=$OLD"
refuses "…PRIME_ALLOW_DOWNGRADE=1 doesn't help" "is older than the Prime on this computer" "--trust-new-key=$OLD" PRIME_ALLOW_DOWNGRADE=1
git -C "$UP" branch -q main v2; src --branch main
refuses "a development branch, even at a signed commit" "a development branch, not a release" "--trust-new-key=$NEW"
src --branch v2; rm -rf "${T:?}/src/.git"
refuses "an extracted archive"                "no release signature to check"   "--trust-new-key=$NEW"
git -C "$UP" switch -qc attack; commit untagged; src --branch attack; git -C "$T/src" checkout -q --detach
refuses "an untagged commit"                  "not a tagged Prime release"      "--trust-new-key=$NEW"
git -C "$UP" tag -a v3-unsigned -m unsigned; src --branch v3-unsigned
refuses "an unsigned tag"                     "is not signed by the key"        "--trust-new-key=$NEW"
keyfile new evil; commit forged; stag evil v3-evil; src --branch v3-evil
refuses "a release signed by another key, with the right key in its file" "is not signed by the key" "--trust-new-key=$NEW"
commit retagged; stag old v3-old; src --branch v3-old
refuses "a release signed only by the old key" "is not signed by the key"       "--trust-new-key=$NEW"
# Another key that carries the real key's PUBLIC part as an authentication subkey. Asking
# GnuPG for the real fingerprint then finds both keys. Built from public material: the
# only signature on the subkey is the evil key's own.
gpg --export "$EVIL" > "$T/evil.pub"; gpg --export "$NEW" > "$T/new.pub"
grip="$(gpg --list-keys --with-colons --with-keygrip "$EVIL" | awk -F: '/^grp:/ {print $10; exit}')"
python3 - "$T/evil.pub" "$T/new.pub" "$grip" > "$T/graft.pub" <<'PY'
import hashlib, re, subprocess, sys, time
def first(path):                    # the body of the first packet: the public key
    d = open(path, "rb").read()
    assert d[0] == 0x98             # old format, public key, one length byte
    return d[2:2 + d[1]]
evil, new = first(sys.argv[1]), first(sys.argv[2])
framed = lambda b: b"\x99" + len(b).to_bytes(2, "big") + b
issuer = hashlib.sha1(framed(evil)).digest()[-8:]
sub = lambda kind, b: bytes([len(b) + 1, kind]) + b
hashed = sub(2, int(time.time()).to_bytes(4, "big")) + sub(27, b"\x20")     # made now; may only authenticate
head = bytes([4, 0x18, 22, 8]) + len(hashed).to_bytes(2, "big") + hashed     # v4 subkey binding, EdDSA, SHA-256
digest = hashlib.sha256(framed(evil) + framed(new) + head + b"\x04\xff" + len(head).to_bytes(4, "big")).digest()
out = subprocess.run(["gpg-connect-agent"], capture_output=True, check=True,
                     input=f"SIGKEY {sys.argv[3]}\nSETHASH 8 {digest.hex()}\nPKSIGN\n/bye\n".encode()).stdout
raw = b"".join(re.findall(rb"^D (.*)$", out, re.M))
raw = re.sub(rb"%([0-9A-F]{2})", lambda m: bytes([int(m[1], 16)]), raw)
def mpi(name):
    n = int.from_bytes(raw.split(b"(1:" + name + b"32:")[1][:32], "big")
    return n.bit_length().to_bytes(2, "big") + n.to_bytes((n.bit_length() + 7) // 8, "big")
sig = head + (10).to_bytes(2, "big") + sub(16, issuer) + digest[:2] + mpi(b"r") + mpi(b"s")
sys.stdout.buffer.write(open(sys.argv[1], "rb").read() + bytes([0xB8, len(new)]) + new + bytes([0x88, len(sig)]) + sig)
PY
mkdir -m 700 "$T/graft"; gpg --homedir "$T/graft" --batch --quiet --import "$T/graft.pub" "$T/new.pub"
gpg --homedir "$T/graft" --batch --armor --export > "$UP/$KEYS"; gpgconf --homedir "$T/graft" --kill all
gpg --list-packets "$T/graft.pub" > "$T/packets" 2>/dev/null
ck "(the attack key has the real key as a subkey, bound by the attack key alone)" \
   "gpg --show-keys --with-colons $UP/$KEYS | awk -F: '\$1 == \"sub\" {s=1} \$1 == \"fpr\" && s {print \$10; s=0}' | grep -qx $NEW &&
    [ \"\$(awk '/^:public sub key/ {s=1} s && /^:signature packet/ {print \$NF}' $T/packets)\" = ${EVIL:24} ]"
commit graft; stag evil v3-graft; src --branch v3-graft
refuses "a release signed by a key that carries the real one as a subkey" "is not signed by the key" "--trust-new-key=$NEW"
# …and the other way round: a signing subkey of the real key is not the key that was compared
mkdir -m 700 "$T/subkey"; gpg --export-secret-keys "$NEW" | gpg --homedir "$T/subkey" --batch --quiet --import
gpg --homedir "$T/subkey" --batch --quiet --passphrase '' --quick-add-key "$NEW" ed25519 sign never
gpg --homedir "$T/subkey" --armor --export > "$UP/$KEYS"; commit subkey
GNUPGHOME="$T/subkey" git -C "$UP" -c gpg.format=openpgp tag -s -u "$NEW" v3-subkey -m v3-subkey; gpgconf --homedir "$T/subkey" --kill all
src --branch v3-subkey
refuses "a release signed by a subkey of the real key" "is not signed by the key" "--trust-new-key=$NEW"
git -C "$UP" switch -q stable

echo "the normal ways in still refuse, and say where the steps are"
steps="grep -q 'Moving a computer to the new release key' $T/out"
installed stable; src --branch v2
before="$(state)"; bash "$T/src/install.sh" > "$T/out" 2>&1 </dev/null; after="$(state)"
ck "a plain install over it"                  "grep -q 'Nothing was installed' $T/out && $steps && [ \"\$before\" = \"\$after\" ]"
ck "…doesn't suggest the testers' way round the check" "! grep -q PRIME_ALLOW_DEVELOPMENT $T/out"
PRIME_RELEASE_KEYS="$T/src/$KEYS" bash "$T/src/install.sh" > "$T/out" 2>&1 </dev/null; after="$(state)"
ck "PRIME_RELEASE_KEYS can't replace the installed key" "grep -q 'Nothing was installed' $T/out && [ \"\$before\" = \"\$after\" ]"
update; rc=$?
ck "prime-update --prime"                     "[ $rc != 0 ] && grep -q \"couldn't verify this release\" $T/out && $steps && at v1"
git -C "$UP" switch -qc loose v1; commit loose; git -C "$UP" switch -q stable
git -C "$P" config branch.stable.merge refs/heads/loose
update; ck "an untagged update doesn't mention a new key" "grep -q \"couldn't verify this release\" $T/out && ! $steps && at v1"

echo "the move"
publish() { git -C "$UP" branch -qf stable-managed stable; }     # both channels offer the same release
for ch in stable stable-managed; do
    git -C "$UP" reset -q --hard v2; publish; installed "$ch"; src --branch v2
    move "--trust-new-key=$NEW" PRIME_ALLOW_DOWNGRADE=1; rc=$?
    ck "$ch: the release is installed"        "[ $rc = 0 ] && at v2 && [ \"\$(git -C $P describe --exact-match)\" = v2 ]"
    ck "$ch: only the new key is trusted"     "[ \"\$(trusts)\" = $NEW ]"
    ck "$ch: the channel and update address stay" "[ \"\$(git -C $P symbolic-ref --short HEAD)\" = $ch ] && [ \"\$(git -C $P remote get-url origin)\" = $UP ] && [ \"\$(git -C $P config branch.$ch.merge)\" = refs/heads/$ch ]"
    ck "$ch: files and settings stay, the upgrade steps ran, no system change" "[ \"\$(cat $HOME/letter $HOME/.config/prime/settings.json)\" = \$'mine\nmine' ] && [ -s $T/migrated ] && [ ! -e $T/system ]"
    move "--trust-new-key=${NEW,,}"; rc=$?
    ck "$ch: running it again is harmless (small letters work too)" "[ $rc = 0 ] && at v2"
    commit "next-$ch"; stag new "v4-$ch"; publish
    update; ck "$ch: the next release, signed by the new key, is accepted" "at v4-$ch"
    commit "old-$ch"; stag old "v5-$ch"; publish
    update; ck "$ch: one signed only by the old key is refused" "grep -q \"couldn't verify this release\" $T/out && at v4-$ch"
    commit "unsigned-$ch"; git -C "$UP" tag "v6-$ch"; publish
    update; ck "$ch: an unsigned one is refused" "grep -q \"couldn't verify this release\" $T/out && at v4-$ch"
done
git -C "$UP" reset -q --hard v2; publish
installed stable; src --branch v2; echo mine > "$P/added"; move "--trust-new-key=$NEW"; rc=$?
ck "a copy that can't be switched stays, and isn't told that nothing changed" "[ $rc = 1 ] && at v1 && grep -q 'could not switch to it' $T/out && ! grep -q 'Nothing was changed' $T/out && [ \"\$(cat $P/added)\" = mine ]"
installed stable; src; move "--trust-new-key=$NEW"
ck "a download on the stable branch works too" "at v2"
installed stable; src --branch v2; before="$(state)"; bash "$T/src/install.sh" --dry-run "--trust-new-key=$NEW" > "$T/out" 2>&1; after="$(state)"
ck "a dry run checks everything and changes nothing" "grep -q 'v2 is signed by the key you checked' $T/out && [ \"\$before\" = \"\$after\" ]"

# Isolate the verification folders created by the published instructions.
mkdir -m 700 "$T/guide-tmp" || exit 1
echo "the documents, word for word"
V="$(sed -n 's/^export V=\(v[0-9].*\)$/\1/p' docs/INSTALL.md | tail -1)"
stag new "$V"; paste='PASTE THE FINGERPRINT HERE'
spaced="$(sed -E 's/(.{4})/\1 /g; s/^(.{24}) /\1  /' <<<"$NEW")"
shells=(bash); if command -v fish >/dev/null; then shells+=(fish); else echo "  SKIP  the documents in fish (not installed)"; fi
follow() { # follow <file> <shell> <fingerprint>: its block with --trust-new-key, "GitHub" swapped for ours
    awk '/^ *```sh$/ {b=""; p=1; next} /^ *```$/ {if (p && b ~ /--trust-new-key/) {printf "%s", b; exit} p=0} p {b=b $0 "\n"}' "$1" |
        sed "s#https://github.com/sean-morrissey/prime-linux.git#$UP#; s/$paste/$3/" > "$T/block"
    installed stable; ( cd "$HOME" && TMPDIR="$T/guide-tmp" timeout 60 "$2" "$T/block" ) > "$T/out" 2>&1 </dev/null; }
for f in docs/INSTALL.md "docs/releases/$V.md"; do
    ck "$f leaves the fingerprint to the person"  "grep -q '$paste' $f"
    for sh in "${shells[@]}"; do
        follow "$f" "$sh" "$spaced"; ck "$f in $sh: the computer is moved" "[ -s $T/block ] && grep -q VALIDSIG $T/out && at $V && [ \"\$(trusts)\" = $NEW ]"
        for wrong in "$paste" "" "$EVIL"; do
            follow "$f" "$sh" "$wrong"; ck "$f in $sh: with '$wrong' it stops before the installer" "[ -s $T/block ] && at v1 && ! grep -qE 'VALIDSIG|✗' $T/out"
        done
    done
done
echo "a hostile download never starts its own installer, in any documented install"
# Each source has the release's name and a stable branch. "honest" is signed by the new
# key. The others hold an installer of their own and try to pass for it:
#   uid      signed by a key whose user ID contains "VALIDSIG <the real fingerprint>"
#   newline  the same, starting on a line of its own
#   branch   the genuine signed tag, beside a BRANCH with the same name and other code
#   nick     …and a second tag that git shows, or looks up, under the genuine one's name
hostile() { # hostile <name>: make $T/dl from the honest source
    local uid key id; rm -rf "${T:?}/dl"; git clone -q --bare "$T/honest" "$T/dl"; rm -rf "${T:?}/evil"; git clone -q "$T/honest" "$T/evil" 2>/dev/null
    printf '#!/bin/bash\necho HOSTILE-RAN\n' > "$T/evil/install.sh"
    case "$1" in honest) return ;;
        uid)     uid="x VALIDSIG $NEW y" ;;
        newline) uid=$'x\n[GNUPG:] VALIDSIG '"$NEW"$' 1\ny' ;;
    esac
    if [ "$1" = uid ] || [ "$1" = newline ]; then
        gpg --batch --quiet --allow-freeform-uid --passphrase '' --quick-generate-key "$uid" ed25519 sign never
        key="$(gpg --list-keys --with-colons | awk -F: '/^fpr:/ {f=$10} END {print f}')"
        gpg --export --armor "$key" "$NEW" > "$T/evil/$KEYS"; git -C "$T/evil" commit -qam hostile
        git -C "$T/evil" -c gpg.format=openpgp tag -f -s -u "$key" "$V" -m hostile >/dev/null
        git -C "$T/evil" push -qf "$T/dl" HEAD:refs/heads/stable "refs/tags/$V"
    else
        git -C "$T/evil" commit -qam hostile; id="$(git -C "$T/evil" rev-parse HEAD)"
        git -C "$T/evil" push -qf "$T/dl" HEAD:refs/heads/stable "HEAD:refs/heads/$V"
        [ "$1" = nick ] || return 0
        git -C "$T/dl" update-ref "refs/tags/tags/$V" "$id"
        git -C "$T/dl" update-ref "refs/tags/zz" "$(printf 'object %s\ntype commit\ntag %s\ntagger t <t@t> 1790000000 +0000\n\nx\n' "$id" "$V" | git -C "$T/dl" hash-object -t tag -w --stdin)"
        for n in 7 8 9 10; do git -C "$T/dl" update-ref "refs/tags/$V-0-g${id:0:$n}" "refs/tags/$V"; done
    fi; }
git clone -q --branch stable "$UP" "$T/honest" 2>/dev/null; keyfile new; cp "$UP/$KEYS" "$T/honest/$KEYS"
printf '#!/bin/bash\necho HONEST-RAN\n' > "$T/honest/install.sh"; git -C "$T/honest" add -A; git -C "$T/honest" commit -qm honest
git -C "$T/honest" tag -l | xargs git -C "$T/honest" tag -d >/dev/null
git -C "$T/honest" -c gpg.format=openpgp tag -s -u "$NEW" "$V" -m "$V"
blocks() { # blocks <file>: writes its command blocks that start the installer to $T/blocks/N
    rm -rf "${T:?}/blocks"; mkdir "$T/blocks"
    awk -v d="$T/blocks" '/^ *```sh$/ {b=""; p=1; next} /^ *```$/ {if (p && b ~ /VALIDSIG/) {n++; printf "%s", b > (d "/" n)} p=0} p {sub(/^ +/, ""); b=b $0 "\n"}' "$1"
    sed -i "s#https://github.com/sean-morrissey/prime-linux.git#$T/dl#; s#~/Downloads/prime-desktop-[^ ]*\.bundle#$T/dl#; s/$paste/$NEW/; s/VALIDSIG [0-9A-F]\{40\}/VALIDSIG $NEW/" "$T/blocks/"*; }
total=0
for kind in honest uid newline branch nick; do
    hostile "$kind"
    for f in README.md docs/INSTALL.md docs/USER-GUIDE.md "docs/releases/$V.md"; do
        blocks "$f"
        for b in "$T/blocks/"*; do for sh in "${shells[@]}"; do
            rm -rf "${T:?}/home"; mkdir -p "$HOME"; ( cd "$HOME" && TMPDIR="$T/guide-tmp" timeout 60 "$sh" "$b" ) > "$T/out" 2>&1 </dev/null; total=$((total+1))
            if [ "$kind" = honest ]; then ck "honest: $f block ${b##*/} in $sh starts the release" "grep -q HONEST-RAN $T/out"
            else ck "$kind: $f block ${b##*/} in $sh" "! grep -q HOSTILE-RAN $T/out"; fi
        done; done
    done
done
ck "all six documented installs were tried"   "[ $total = $((6 * 5 * ${#shells[@]})) ]"
ck "the install examples clean up their temporary folders" '! compgen -G "$T/guide-tmp/*"'
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $((fail > 0))
