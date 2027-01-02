#!/usr/bin/env bash
# tests/check-public-install-policy.sh — a public install is a signed one.
#   * install.sh refuses main, feature branches, untagged and wrongly signed code
#     unless PRIME_ALLOW_DEVELOPMENT=1; a signed release lands on stable and follows it;
#   * boot.sh gets stable, checks an update with the installed key before using it,
#     and never takes a newer copy back;
#   * the docs offer that route only, and docs/INSTALL.md's upgrade commands, run
#     word for word, end on the signed candidate and then fetch its new packages.
# Everything is a throwaway HOME with local repositories and disposable keys. pacman
# is missing from the PATH install.sh gets, so no run can get past its checks; the
# theme, migration and service commands prime-update calls are stand-ins.
set -u
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
ROOT="$PWD"
T="$(mktemp -d)"; trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1; rm -rf "$T"' EXIT
fail=0
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          | /' "$T/out" 2>/dev/null | tail -12; fail=$((fail+1)); fi; }
unset PRIME_ALLOW_DEVELOPMENT PRIME_ALLOW_DOWNGRADE PRIME_RELEASE_KEYS PRIME_REQUIRE_SIGNED PRIME_REF PRIME_BRANCH PRIME_REPO PRIME_PANEL
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS
export HOME="$T/home" GNUPGHOME="$T/gpg" GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export XDG_RUNTIME_DIR="$T/run" PRIME_NO_PANEL=1 PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 GSETTINGS_BACKEND=memory
mkdir -p "$HOME/Downloads" "$T/bin" "$T/nopac"; mkdir -m 700 "$T/gpg" "$T/run"
git config --global user.name t; git config --global user.email t@t; git config --global init.defaultBranch stable
for who in good evil; do gpg --batch --quiet --passphrase '' --quick-generate-key "$who <$who@test.invalid>" ed25519 sign never; done
fpr() { gpg --list-keys --with-colons "$1" | awk -F: '/^fpr:/ {print $10; exit}'; }
INSTALLED="$HOME/.local/share/prime-linux"

# "GitHub": the real installer, updater and signature check; stand-ins for the rest
UP="$T/up"; KEYS=layer/system/release/release-keys.asc
git init -q "$UP"; mkdir -p "$UP/layer/bin" "$UP/layer/system/release"
cp install.sh "$UP/"; cp layer/bin/prime-update layer/bin/prime-release-verify "$UP/layer/bin/"
for c in prime-migrate prime-addon prime-theme; do printf '#!/bin/sh\nexit 0\n' > "$UP/layer/bin/$c"; done
chmod +x "$UP/layer/bin/"*
gpg --export --armor "$(fpr good)" > "$UP/$KEYS"
day=1
commit() { echo "$1" > "$UP/file"; git -C "$UP" add -A; day=$((day+1))
           GIT_AUTHOR_DATE="2026-10-$day 12:00" GIT_COMMITTER_DATE="2026-10-$day 12:00" git -C "$UP" commit -qm "$1"; }
stag() { git -C "$UP" -c gpg.format=openpgp tag -s -u "$(fpr "$1")" "$2" -m "$2"; }
head_of() { git -C "$1" rev-parse HEAD; }

# install.sh gets a PATH without pacman: accepted code stops at "pacman not found"
for c in bash env dirname date git cat sed grep awk mktemp chmod rm mkdir uname readlink gpg gpgconf gpg-agent tr; do
    ln -s "$(command -v "$c")" "$T/nopac/$c"; done
printf '#!/bin/bash\n[ "${1:-}" = -u ] && { echo 1000; exit; }; exec %s "$@"\n' "$(command -v id)" > "$T/nopac/id"; chmod +x "$T/nopac/id"
inst() { env PATH="$T/nopac" "${@:2}" bash "$1/install.sh" > "$T/out" 2>&1; }
src() { rm -rf "$T/src"; git clone -q "$@" "$UP" "$T/src" 2>/dev/null; }
refused="grep -q 'Nothing was installed' $T/out && ! grep -q 'pacman not found' $T/out"
accepted="grep -q 'pacman not found' $T/out"

echo "install.sh"
commit v1; stag good v1; src; inst "$T/src"
ck "the signed stable release is accepted"              "$accepted && grep -q 'verified: v1' $T/out"
src --branch v1; inst "$T/src"
ck "so is its tag, checked out by itself"               "$accepted && grep -q 'verified: v1' $T/out"
commit untagged; src; inst "$T/src"
ck "an untagged commit on stable is refused"            "$refused"
ck "and it says how to get the signed release"          "grep -q 'docs/INSTALL.md' $T/out"
stag evil v2-evil; src; inst "$T/src"
ck "a stable commit signed by another key is refused"   "$refused"
git -C "$UP" branch -q main v1; src --branch main; inst "$T/src"
ck "main is refused, even at a signed commit"           "$refused"
inst "$T/src" PRIME_ALLOW_DEVELOPMENT=1
ck "PRIME_ALLOW_DEVELOPMENT=1 installs it, with a warning" "$accepted && grep -q 'not a signed Prime release' $T/out"
env PATH="$T/nopac" bash "$T/src/install.sh" --dry-run > "$T/out" 2>&1
ck "a dry run says the real one would stop"             "$accepted && grep -q 'A real install would stop here' $T/out"
rm -rf "$T/src/.git"; inst "$T/src"
ck "an extracted archive (no signature) is refused"     "! $accepted && grep -q 'no release signature' $T/out"
ck "none of these left anything in the home folder"     "[ ! -e $INSTALLED ] && [ ! -e $XDG_STATE_HOME ]"
# replacing an installed signed copy: its key decides, not the one in the download
git clone -q --branch v1 "$UP" "$INSTALLED" 2>/dev/null; git -C "$INSTALLED" switch -qc stable
gpg --export --armor "$(fpr evil)" > "$UP/$KEYS"; commit v2; stag evil v2; src; inst "$T/src"
ck "a download that brings its own key is refused over an installed copy" "$refused"
gpg --export --armor "$(fpr good)" > "$UP/$KEYS"; commit v3; stag good v3
mkdir -p "$HOME/.config/prime"; touch "$HOME/.config/prime/install.conf"
git -C "$INSTALLED" switch -qc main; inst "$INSTALLED"
ck "repairing an installed test copy goes on, and names its channel" "$accepted && grep -q \"test channel (main)\" $T/out"

echo "the installer's copy step"
step2="$(sed -n '/^# ── 2\. put Prime/,/^LAYER=/p' install.sh | sed '$d')"
place() { # place <source> <channel>: only step 2, with the real git commands
    ( set -eu; SRC="$1"; CHANNEL="$2"; PRIME_HOME="$INSTALLED"; DRY=0; STAMP=x
      step() { :; }; ok() { :; }; info() { :; }; warn() { :; }; run() { "$@"; }; eval "$step2" ) > "$T/out" 2>&1; }
follows="[ \"\$(git -C $INSTALLED symbolic-ref --short HEAD)\" = stable ] && git -C $INSTALLED fetch -q && [ \"\$(git -C $INSTALLED rev-parse '@{upstream}')\" = \"\$(git -C $UP rev-parse stable)\" ]"
ck "the copy step was found" "grep -q 'checkout --quiet -B' <<<\"\$step2\""
src; place "$T/src" stable
ck "an install over a main copy moves to stable and follows it" "$follows"
rm -rf "$INSTALLED"; src; place "$T/src" stable
ck "a fresh install follows stable"                     "$follows"
rm -rf "$INSTALLED"; src --branch v3; place "$T/src" stable
ck "a release tag ends up on stable and follows it"     "$follows"
rm -rf "$INSTALLED"; git clone -q --branch v3 "$UP" "$INSTALLED" 2>/dev/null; place "$INSTALLED" stable
ck "also when it was cloned straight into place"        "$follows"

echo "boot.sh"
# a stand-in install.sh from here on: boot.sh really runs what it downloaded
printf '#!/bin/bash\necho "INSTALLER-RAN $(cat "$(dirname "$0")/file")"\n' > "$UP/install.sh"
for c in pacman systemctl notify-send; do printf '#!/bin/sh\nexit 0\n' > "$T/bin/$c"; done
printf '#!/bin/sh\necho SUDO-RAN "$@"\nexit 1\n' > "$T/bin/sudo"
printf '#!/bin/bash\n[ "${1:-}" = -u ] && { echo 1000; exit; }; exec %s "$@"\n' "$(command -v id)" > "$T/bin/id"; chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH"
boot() { env PRIME_REPO="$UP" "$@" timeout 60 bash "$ROOT/boot.sh" > "$T/out" 2>&1; }
rm -rf "$INSTALLED"; commit v4; stag good v4; boot PRIME_REF=main
ck "main is refused before anything is downloaded"      "grep -q 'not a signed release channel' $T/out && [ ! -e $INSTALLED ]"
boot PRIME_REF=main PRIME_ALLOW_DEVELOPMENT=1
ck "a tester can ask for it"                            "[ \"\$(git -C $INSTALLED symbolic-ref --short HEAD)\" = main ]"
boot
ck "from a main copy, plain boot.sh moves to stable and follows it" "grep -q 'INSTALLER-RAN v4' $T/out && $follows"
rm -rf "$INSTALLED"; boot
ck "a fresh run gets stable"                            "grep -q 'INSTALLER-RAN v4' $T/out && $follows"
good="$(head_of "$INSTALLED")"; commit v5; boot
ck "an unsigned update is refused, nothing runs or moves" "grep -q 'Nothing was changed' $T/out && ! grep -q INSTALLER-RAN $T/out && [ \"\$(git -C $INSTALLED rev-parse HEAD)\" = $good ]"
stag good v5; boot
ck "the same update, signed, is taken"                  "grep -q 'INSTALLER-RAN v5' $T/out"
git -C "$INSTALLED" switch -qc main; echo newer > "$INSTALLED/file"; git -C "$INSTALLED" commit -qam newer; new="$(head_of "$INSTALLED")"; boot
ck "a test copy newer than stable is not taken back"    "[ \"\$(git -C $INSTALLED rev-parse HEAD)\" = $new ] && grep -q 'stays as it is' $T/out"

echo "docs/INSTALL.md, word for word"
V="$(sed -n 's/^export V=\(v[0-9].*\)$/\1/p' docs/INSTALL.md | tail -1)"
# the first ```sh block after a line that starts with $1
block() { awk -v h="$1" 'index($0, h) == 1 {f=1} f && /^```$/ {exit} f && p {print} f && /^```sh$/ {p=1}' docs/INSTALL.md; }
upgrade="$(block '## Upgrade from a previous')"; small="$(block 'A smaller ')"
ck "the upgrade block names the bundle and both updates" "grep -q 'prime-desktop-.*\.bundle' <<<\"\$upgrade\" && grep -q '^prime-update --prime' <<<\"\$upgrade\" && grep -qE '^prime-update( |\$)[^-]*' <<<\"\$(tail -1 <<<\"\$upgrade\")\""
base="$(head_of "$UP")"; git -C "$UP" switch -qc candidate; commit candidate; stag good "$V"
file="$HOME/Downloads/prime-desktop-${V#v}.bundle"
# typing prime-update: --prime is the installed updater; the full one needs a real
# system, so it only leaves a note of when it ran
cat > "$T/bin/prime-update" <<SH
#!/bin/bash
if [ "\${1:-}" = --prime ]; then exec "$INSTALLED/layer/bin/prime-update" --prime; fi
echo "FULL \$(git -C "$INSTALLED" rev-parse HEAD) \$(git -C "$INSTALLED" remote get-url origin)" >> "$T/full"
SH
chmod +x "$T/bin/prime-update"
upgrade_run() { # upgrade_run <commands> [shell]: a computer on the newest stable release follows them
    rm -rf "$INSTALLED" "$T/full"; git clone -q --branch stable "$UP" "$INSTALLED"; git -C "$INSTALLED" checkout -q -B stable "$base"
    ( cd "$HOME" && timeout 120 "${2:-bash}" -c "$1" ) > "$T/out" 2>&1 </dev/null; }
done_ok="[ \"\$(cat $T/full)\" = \"FULL \$(git -C $UP rev-parse $V^{commit}) $UP\" ] && [ \"\$(git -C $INSTALLED symbolic-ref --short HEAD)\" = stable ]"
git -C "$UP" bundle create -q "$file" "$V"
upgrade_run "$upgrade"
ck "stable to the candidate, then its packages, from GitHub again" "$done_ok"
prime-update --prime > "$T/out" 2>&1 </dev/null
ck "afterwards the older stable channel changes nothing" "grep -q 'ahead of its update channel' $T/out && $done_ok"
if command -v fish >/dev/null; then
    upgrade_run "$upgrade" fish
    ck "the same in fish, CachyOS's terminal shell"     "$done_ok"
else echo "  SKIP  the upgrade in fish (not installed)"; fi
# rc.7's own notes move a computer to the new release key instead: tests/check-key-move.sh
git -C "$UP" bundle create -q "$file" "$V" "^$base"
upgrade_run "$(awk -v s="$small" '/^git clone --bare/ {print s; next} {print}' <<<"$upgrade")"
ck "the same with the smaller bundle"                   "$done_ok"
# an unsigned candidate stops at the installed updater
git -C "$UP" tag -d "$V" >/dev/null; git -C "$UP" tag "$V"; git -C "$UP" bundle create -q "$file" "$V"
upgrade_run "$upgrade"
ck "an unsigned candidate is refused"                   "grep -q \"couldn't verify this release\" $T/out && [ \"\$(git -C $INSTALLED rev-parse HEAD)\" = $base ]"

echo "one way in"
: > "$T/out"
ck "no page pipes a script from the internet into a shell" "! git grep -nE 'curl[^|]*boot\.sh[^|]*\| *bash' -- README.md boot.sh docs ':!docs/audits' ':!docs/RE[DV]*'"
ck "every clone command in the guides names stable or a release" "! grep -nE 'git clone.*prime-linux(\.git)?' README.md docs/INSTALL.md docs/USER-GUIDE.md docs/PRIME-LAYER.md | grep -vE -- '--branch (stable|\"\\\$V\") '"
# Isolate the verification folders created by the published instructions.
mkdir -m 700 "$T/guide-tmp" || exit 1
# each guide's install commands, run as written in both shells CachyOS people have,
# with "GitHub" and the fingerprint swapped for the ones made here
git -C "$UP" switch -q stable
guide() { # guide <file> <shell>: its block with the signature check
    awk '/^ *```sh$/ {b=""; p=1; next} /^ *```$/ {if (b ~ /--branch stable/ && b ~ /VALIDSIG/) {printf "%s", b; exit} p=0} p {sub(/^ +/, ""); b=b $0 "\n"}' "$1" |
        sed "s#https://github.com/sean-morrissey/prime-linux.git#$UP#; s/VALIDSIG [0-9A-Z]*/VALIDSIG $(fpr good)/" > "$T/block"
    rm -rf "$HOME/prime-linux"; ( cd "$HOME" && TMPDIR="$T/guide-tmp" timeout 60 "$2" "$T/block" ) > "$T/out" 2>&1 </dev/null; }
shells=(bash); if command -v fish >/dev/null; then shells+=(fish); else echo "  SKIP  the guides in fish (not installed)"; fi
for sh in "${shells[@]}"; do for f in README.md docs/INSTALL.md docs/USER-GUIDE.md; do
    guide "$f" "$sh"; ck "$f in $sh: the signed release installs" "grep -q 'INSTALLER-RAN v5' $T/out"
done; done
gpg --export --armor "$(fpr good)" "$(fpr evil)" > "$UP/$KEYS"; commit v6; stag evil v6
for f in README.md docs/INSTALL.md docs/USER-GUIDE.md; do
    guide "$f" bash; ck "$f: a release signed by another key never starts the installer" "[ -s $T/block ] && ! grep -q INSTALLER-RAN $T/out"
done
if git rev-parse -q --verify 'refs/tags/v2026.12.2^{commit}' >/dev/null; then
    pkgs() { grep -E '^[a-z]' | sort; }
    new_pkgs="$(comm -13 <(git show v2026.12.2:os/arch/packages.txt | pkgs) <(pkgs < os/arch/packages.txt))"
    ck "every package added since v2026.12.2 is named in the upgrade steps" "for p in \$new_pkgs; do grep -q \"\$p\" docs/INSTALL.md || exit 1; done"
else echo "  SKIP  packages added since v2026.12.2 (that tag is not in this checkout)"; fi
ck "the install examples clean up their temporary folders" '! compgen -G "$T/guide-tmp/*"'
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
