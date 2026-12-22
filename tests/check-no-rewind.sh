#!/usr/bin/env bash
# tests/check-no-rewind.sh — Prime never goes back to an old version by itself.
#   * install.sh run from an old clone (the ~/prime-linux made for the first
#     install) hands over to the newer installed copy instead of putting the old
#     one back — also when the two have no history in common;
#   * prime-update follows GitHub after the repo's history was restarted (a
#     fast-forward can't), but never over files someone edited;
#   * a computer on the managed channel with a newer Prime than the channel says so
#     (not "up to date"), stays put, and takes the next signed release normally.
# Everything happens in a temporary HOME with throwaway git repos; no pacman.
set -u
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
ROOT="$PWD"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_CONFIG_NOSYSTEM=1
export HOME="$T/home"; mkdir -p "$HOME"; git config --global init.defaultBranch main
# the throwaway HOME carries the XDG dirs with it: without this the tools under
# test read and write the real ~/.config, ~/.local/state and ~/.cache
export XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export XDG_RUNTIME_DIR="$HOME/.run"; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
commit() { GIT_AUTHOR_DATE="$2" GIT_COMMITTER_DATE="$2" git -C "$1" commit -qam "$3"; }
INSTALLED="$HOME/.local/share/prime-linux"
STUB='#!/usr/bin/env bash
echo "INSTALLED-COPY-RAN $*"'

# a PATH without pacman: a run that isn't handed over stops at "pacman not found"
mkdir -p "$T/bin"
for c in bash env dirname date git cat sed mkdir uname readlink; do ln -s "$(command -v "$c")" "$T/bin/$c"; done
# the installer refuses root; CI containers and sandboxes often are root
printf '#!%s\n[ "${1:-}" = -u ] && { echo 1000; exit; }; exec %s "$@"\n' "$(command -v bash)" "$(command -v id)" > "$T/bin/id"; chmod +x "$T/bin/id"
run_install() { env PATH="$T/bin" bash "$1/install.sh" --dry-run "${@:2}" > "$T/out" 2>&1; }

echo "install.sh from an old clone"
# one history: the old clone is behind the installed copy
git init -q "$T/one"; cp "$ROOT/install.sh" "$T/one/"; git -C "$T/one" add -A; commit "$T/one" 2026-10-02T12:00 old
git clone -q "$T/one" "$HOME/prime-linux"
printf '%s\n' "$STUB" > "$T/one/install.sh"; commit "$T/one" 2026-10-13T12:00 new
git clone -q "$T/one" "$INSTALLED"
run_install "$HOME/prime-linux" --yes
ck "an older clone hands over to the installed copy"       "grep -q 'INSTALLED-COPY-RAN --dry-run --yes' $T/out"
ck "and says why"                                           "grep -q 'never takes Prime back' $T/out"
ck "the installed copy is untouched"                        "[ \"\$(git -C $INSTALLED log -1 --format=%s)\" = new ]"
PRIME_ALLOW_DOWNGRADE=1 run_install "$HOME/prime-linux"
ck "PRIME_ALLOW_DOWNGRADE=1 installs the old one anyway"    "! grep -q INSTALLED-COPY-RAN $T/out && grep -q 'pacman not found' $T/out"

# restarted history: nothing in common, the clone's commit is older
rm -rf "$INSTALLED"; git init -q "$INSTALLED"; printf '%s\n' "$STUB" > "$INSTALLED/install.sh"
git -C "$INSTALLED" add -A; commit "$INSTALLED" 2026-10-13T12:00 restarted
run_install "$HOME/prime-linux"
ck "no history in common: the older one still hands over"   "grep -q INSTALLED-COPY-RAN $T/out"

# a newer source installs as before
GIT_COMMITTER_DATE=2026-09-01T12:00 git -C "$INSTALLED" commit -q --amend --no-edit
run_install "$HOME/prime-linux"
ck "a newer source is installed (not handed over)"          "! grep -q INSTALLED-COPY-RAN $T/out && grep -q 'pacman not found' $T/out"

echo "prime-update after GitHub's history was restarted"
rm -rf "$INSTALLED" "$T/one"
git init -q "$T/old"; cp -a "$ROOT/layer" "$T/old/"; git -C "$T/old" add -A; commit "$T/old" 2026-10-02T12:00 old
git init -q "$T/new"; cp -a "$ROOT/layer" "$T/new/"; echo new > "$T/new/NEW"; git -C "$T/new" add -A; commit "$T/new" 2026-10-13T12:00 new
git clone -q --bare "$T/new" "$T/github.git"
git clone -q "$T/old" "$INSTALLED"; git -C "$INSTALLED" remote set-url origin "$T/github.git"
mkdir -p "$HOME/.config/systemd/user"
up() { env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE PRIME_NO_PANEL=1 PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 \
        timeout 120 bash "$INSTALLED/layer/bin/prime-update" --prime > "$T/out" 2>&1 </dev/null; }
echo edited >> "$INSTALLED/layer/bin/prime-about"
up
ck "edited files: left alone"                               "[ \"\$(git -C $INSTALLED log -1 --format=%s)\" = old ]"
# The wording is main's (e7ca95a), which says what happened and offers the way
# out rather than only reporting it; assert the offer, not just the complaint.
ck "edited files: says so, and offers the way out"          "grep -q 'were changed on this computer' $T/out && grep -q 'set-aside' $T/out"
git -C "$INSTALLED" checkout -q -- layer/bin/prime-about
up
ck "unedited copy: moves to the new history"                "[ \"\$(git -C $INSTALLED log -1 --format=%s)\" = new ] && [ -f $INSTALLED/NEW ]"
ck "and says so"                                            "grep -q 'history was restarted' $T/out"

echo "prime-update when the channel is older than what is installed"
# A replica of a managed computer: a bare repository stands in for GitHub, a
# throwaway key for the release key. The updater and the signature check are the
# shipped ones; the desktop steps after them are stand-ins.
if ! command -v gpg >/dev/null; then echo "  FAIL  gpg is needed for the managed-channel checks"; fail=$((fail+1)); else
M="$HOME/.local/share/prime-linux"; U="$T/managed"; KEYS=layer/system/release/release-keys.asc
rm -rf "$M"; export GNUPGHOME="$T/gpg"; mkdir -m 700 "$GNUPGHOME"
trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1; rm -rf "$T"' EXIT
fpr() { gpg --list-keys --with-colons "$1" 2>/dev/null | awk -F: '/^fpr:/ {print $10; exit}'; }
for who in current retired; do gpg --batch --quiet --passphrase '' --quick-generate-key "$who <$who@test.invalid>" ed25519 sign never 2>/dev/null; done
release() {   # release <version> <key, or none>: commit it, and tag it signed
    echo "$1" > "$U/VERSION"; git -C "$U" add -A; git -C "$U" commit -qm "$1"
    [ "$2" = none ] || git -C "$U" -c gpg.format=openpgp tag -s -u "$(fpr "$2")" "$1" -m "$1"
}
mkdir -p "$U/layer/bin" "$U/layer/system/release"
cp layer/bin/prime-update layer/bin/prime-release-verify "$U/layer/bin/"
for tool in prime-migrate prime-addon prime-theme; do printf '#!/bin/sh\nexit 0\n' > "$U/layer/bin/$tool"; chmod +x "$U/layer/bin/$tool"; done
gpg --export --armor "$(fpr current)" > "$U/$KEYS"
git init -q -b stable-managed "$U"
release v1 retired                                   # the channel's newest: older, and signed by a key no longer trusted
git clone -q --bare "$U" "$T/channel.git"; git -C "$U" remote add origin "$T/channel.git"
release v2-rc current                                # what is installed: a newer release candidate
git clone -q "$U" "$M"; git -C "$M" remote set-url origin "$T/channel.git"
git -C "$M" fetch -q; git -C "$M" branch -q --set-upstream-to=origin/stable-managed
mkdir -p "$HOME/.config/prime" "$HOME/.config/hypr"
echo '{"rounding":14}' > "$HOME/.config/prime/settings.json"; echo mine > "$HOME/.config/hypr/custom.lua"
prefs() { cat "$HOME/.config/prime/settings.json" "$HOME/.config/hypr/custom.lua" "$M/$KEYS" | sha256sum; }
prefs_before="$(prefs)"
mkdir -p "$T/stub"; for c in systemctl hyprctl sudo; do printf '#!/bin/sh\nexit 1\n' > "$T/stub/$c"; chmod +x "$T/stub/$c"; done
mup() { env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u DBUS_SESSION_BUS_ADDRESS -u PRIME_PANEL \
        PATH="$T/stub:$PATH" PRIME_NO_PANEL=1 ${1:+"$1"} timeout 120 bash "$M/layer/bin/prime-update" --prime > "$T/out" 2>&1 </dev/null; }
at() { [ "$(git -C "$M" log -1 --format=%s)" = "$1" ]; }
mup; rc=$?
ck "ahead of the channel: finishes normally"                "[ $rc = 0 ]"
ck "ahead of the channel: says so"                          "grep -q 'ahead of its update channel (stable-managed)' $T/out"
ck "ahead of the channel: waits for the next release"       "grep -q 'Done.*[Ww]aiting for the next approved release' $T/out"
ck "ahead of the channel: never claims to be up to date"    "! grep -qi 'up to date' $T/out"
ck "ahead of the channel: no signature scare for an older release" "! grep -qi 'verify\|signature' $T/out"
ck "ahead of the channel: not moved back"                   "at v2-rc"
mup PRIME_PANEL=1
ck "the window's last line says it too"                     "grep -q '^@summary .*Waiting for the next approved release' $T/out"
release v3 none; git -C "$U" push -q origin stable-managed
mup
ck "an unsigned newer version is refused"                   "at v2-rc && grep -q \"couldn't verify this release\" $T/out"
release v4 current; git -C "$U" push -q origin stable-managed --tags
installed_was="$(git -C "$M" rev-parse HEAD)"
mup; rc=$?
ck "the next signed release installs normally"              "[ $rc = 0 ] && at v4 && [ \"\$(cat $M/VERSION)\" = v4 ]"
ck "it moved forward, not back"                             "git -C $M merge-base --is-ancestor $installed_was HEAD"
ck "settings and the trusted key are unchanged"             "[ \"\$(prefs)\" = '$prefs_before' ]"
ck "still on the managed channel"                           "[ \"\$(git -C $M symbolic-ref --short HEAD)\" = stable-managed ]"
mup
ck "on the channel's newest release: up to date"            "at v4 && grep -q 'already up to date' $T/out && ! grep -q 'ahead of' $T/out"
# the channel is wound back to an older, properly signed release: the computer stays
git -C "$T/channel.git" update-ref refs/heads/stable-managed "$(git -C "$M" rev-parse 'v2-rc^{commit}')"
mup
ck "a channel wound back never takes the computer with it"  "at v4 && grep -q 'ahead of its update channel' $T/out && ! grep -q 'already up to date' $T/out"
fi

[ $fail = 0 ] || sed 's/^/      | /' "$T/out" | tail -20
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
