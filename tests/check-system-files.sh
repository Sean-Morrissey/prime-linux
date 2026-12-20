#!/usr/bin/env bash
# install-system.sh and files that were there before Prime: a login theme called
# "prime", an administrator's sddm setting. Installing keeps a copy of each (once),
# uninstalling puts them back exactly; Prime's own files from an earlier install
# aren't mistaken for someone else's. Under a --root folder: nothing here changes.
#   bash tests/check-system-files.sh
set -euo pipefail
cd "$(dirname "$0")/.."
r=$(mktemp -d); trap 'rm -rf "$r"' EXIT
n=0; pass() { n=$((n+1)); echo "  PASS  $1"; }
inst() { bash layer/system/install-system.sh "$@" --root "$r" >/dev/null 2>&1; }
mkdir -p "$r/etc/sddm.conf.d" "$r/usr/share/sddm/themes/prime"
printf '[Theme]\nCurrent=corporate\n' > "$r/etc/sddm.conf.d/prime-theme.conf"
echo "// someone's own theme" > "$r/usr/share/sddm/themes/prime/Main.qml"
echo "extra" > "$r/usr/share/sddm/themes/prime/their-extra.png"
cp layer/system/login/sddm-prime/theme.conf "$r/usr/share/sddm/themes/prime/theme.conf"   # identical, still theirs
chmod 600 "$r/etc/sddm.conf.d/prime-theme.conf"
inst install --no-enable --no-security
cmp -s layer/system/login/sddm-prime.conf "$r/etc/sddm.conf.d/prime-theme.conf"
cmp -s layer/system/login/sddm-prime/Main.qml "$r/usr/share/sddm/themes/prime/Main.qml"
grep -q corporate "$r/var/lib/prime-linux/saved/etc/sddm.conf.d/prime-theme.conf"
[ -e "$r/var/lib/prime-linux/saved/usr/share/sddm/themes/prime/theme.conf" ]
[ ! -e "$r/var/lib/prime-linux/saved/usr/local/lib/prime-linux/prime-security" ]
pass "install: Prime's login theme goes in, and what was there before (even an identical file) is kept"
echo "// changed again by someone" > "$r/usr/share/sddm/themes/prime/Main.qml"
inst install --no-enable --no-security
grep -q "someone's own theme" "$r/var/lib/prime-linux/saved/usr/share/sddm/themes/prime/Main.qml"
pass "installing again (an update) keeps the original copy, not Prime's or a later one"
inst uninstall
grep -q corporate "$r/etc/sddm.conf.d/prime-theme.conf"
[ "$(stat -c %a "$r/etc/sddm.conf.d/prime-theme.conf")" = 600 ]
grep -q "someone's own theme" "$r/usr/share/sddm/themes/prime/Main.qml"
[ -e "$r/usr/share/sddm/themes/prime/their-extra.png" ]
[ -e "$r/usr/share/sddm/themes/prime/theme.conf" ]
[ ! -e "$r/usr/share/sddm/themes/prime/background.jpg" ]
[ ! -e "$r/usr/local/lib/prime-linux/prime-security" ]
[ ! -e "$r/var/lib/prime-linux" ]
pass "uninstall: their sddm setting and theme are back exactly (permissions too); Prime's files are gone"
r2=$(mktemp -d); trap 'rm -rf "$r" "$r2"' EXIT
bash layer/system/install-system.sh install --no-enable --no-security --root "$r2" >/dev/null 2>&1
bash layer/system/install-system.sh install --no-enable --no-security --root "$r2" >/dev/null 2>&1
[ ! -e "$r2/var/lib/prime-linux/saved" ]
bash layer/system/install-system.sh uninstall --root "$r2" >/dev/null 2>&1
[ ! -e "$r2/usr/share/sddm/themes/prime" ]
[ ! -e "$r2/etc/sddm.conf.d/prime-theme.conf" ]
[ ! -e "$r2/var/lib/prime-linux" ]
pass "a machine that never had them: nothing kept, and uninstall leaves no login theme behind"

# an earlier install stopped while keeping a copy (disk full): the truncated copy isn't trusted
r3=$(mktemp -d); trap 'rm -rf "$r" "$r2" "$r3"' EXIT
mkdir -p "$r3/etc/sddm.conf.d" "$r3/var/lib/prime-linux/saved/etc/sddm.conf.d"
printf '[Theme]\nCurrent=corporate\n' > "$r3/etc/sddm.conf.d/prime-theme.conf"
printf '[The' > "$r3/var/lib/prime-linux/saved/etc/sddm.conf.d/prime-theme.conf"
bash layer/system/install-system.sh install --no-enable --no-security --root "$r3" >/dev/null 2>&1
cmp -s "$r3/var/lib/prime-linux/saved/etc/sddm.conf.d/prime-theme.conf" <(printf '[Theme]\nCurrent=corporate\n')
[ -z "$(find "$r3/var/lib/prime-linux/saved" -name '*.prime-tmp')" ]         # no half-made copy left behind
bash layer/system/install-system.sh uninstall --root "$r3" >/dev/null 2>&1
grep -q corporate "$r3/etc/sddm.conf.d/prime-theme.conf"
pass "a copy cut short by an earlier stopped install is made again from the original, and uninstall puts that back"

# putting a file back fails: uninstall says so and fails, and keeps the copy
r4=$(mktemp -d); trap 'rm -rf "$r" "$r2" "$r3" "$r4"' EXIT
mkdir -p "$r4/usr/share/sddm/themes/prime"
echo "// theirs" > "$r4/usr/share/sddm/themes/prime/Main.qml"
bash layer/system/install-system.sh install --no-enable --no-security --root "$r4" >/dev/null 2>&1
rm -rf "$r4/usr/share/sddm/themes/prime"
echo "not a folder" > "$r4/usr/share/sddm/themes/prime"         # where it goes back can't hold it
if out=$(bash layer/system/install-system.sh uninstall --root "$r4" 2>&1); then
  echo "uninstall succeeded although a file couldn't be put back: $out"; exit 1
fi
grep -q "could not put back" <<<"$out"
! grep -q "removed" <<<"$out"
grep -q theirs "$r4/var/lib/prime-linux/saved/usr/share/sddm/themes/prime/Main.qml"
pass "a file that can't be put back: uninstall fails with a message, and the kept copy stays"

# an install stops part-way (a later file can't go in), then a release changes a file Prime
# already put there: the kept original isn't swapped for Prime's older file
r5=$(mktemp -d); l5=$(mktemp -d); trap 'rm -rf "$r" "$r2" "$r3" "$r4" "$r5" "$l5"' EXIT
mkdir -p "$r5/usr/share/sddm/themes/prime" "$r5/etc/sddm.conf.d/prime-theme.conf"   # a folder: that file can't go in
echo "// theirs" > "$r5/usr/share/sddm/themes/prime/Main.qml"
if bash layer/system/install-system.sh install --no-enable --no-security --root "$r5" >/dev/null 2>&1; then
  echo "the install should have stopped"; exit 1; fi
cmp -s layer/system/login/sddm-prime/Main.qml "$r5/usr/share/sddm/themes/prime/Main.qml"   # Prime's went in first
rmdir "$r5/etc/sddm.conf.d/prime-theme.conf"
cp -a layer "$l5/layer"
echo "// the next release" >> "$l5/layer/system/login/sddm-prime/Main.qml"
bash "$l5/layer/system/install-system.sh" install --no-enable --no-security --root "$r5" >/dev/null 2>&1
grep -q theirs "$r5/var/lib/prime-linux/saved/usr/share/sddm/themes/prime/Main.qml"
bash "$l5/layer/system/install-system.sh" uninstall --root "$r5" >/dev/null 2>&1
grep -q theirs "$r5/usr/share/sddm/themes/prime/Main.qml"
pass "an install that stopped part-way, then a newer release: the original stays kept, and uninstall puts it back"
echo; echo "$n passed"; echo "ALL PASSED"
