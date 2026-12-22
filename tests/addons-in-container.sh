#!/usr/bin/env bash
# tests/addons-in-container.sh — the add-on lifecycle from the built archives, on
# distributions that are not Prime Desktop. Builds the Core and add-ons archives
# from HEAD (tools/package-core.sh) into a temp folder outside the checkout, then
# in each throwaway container, as an ordinary user: unpack Core, install the
# collection, and take the example add-on through
# create → validate → pack → install → enable → run --preview → disable → remove.
# Needs docker and network access inside the containers (to add python3).
#
#   bash tests/addons-in-container.sh
#   IMAGES="archlinux:latest debian:bookworm-slim ubuntu:24.04 fedora:latest" bash tests/addons-in-container.sh
set -u
REPO="$(readlink -f "$(dirname "$(readlink -f "$0")")/..")"
IMAGES="${IMAGES:-archlinux:latest debian:bookworm-slim}"
command -v docker >/dev/null || { echo "  SKIP  docker is not installed (nothing was checked)"; exit 2; }
DIST="$(mktemp -d "${TMPDIR:-/tmp}/prime-addons-dist.XXXXXX")"
trap 'rm -rf "$DIST"' EXIT
bash "$REPO/tools/package-core.sh" "$DIST" >/dev/null || { echo "  FAIL  package-core.sh"; exit 1; }
chmod -R a+rX "$DIST"

# The part that runs inside the container, as the user "friend".
cat > "$DIST/lifecycle.sh" <<'INNER'
set -u
fail=0
ck() { if ( eval "$2" ) >~/ck.log 2>&1; then echo "  PASS  $1"
       else echo "  FAIL  $1"; tail -5 ~/ck.log | sed 's/^/        | /'; fail=$((fail+1)); fi; }
export PRIME_NONINTERACTIVE=1
mkdir -p ~/fake ~/apps
printf '#!/bin/sh\nexit 0\n' > ~/fake/nemo
printf '#!/bin/sh\nprintf "blender %%s\\n" "$@"\n' > ~/fake/blender
chmod +x ~/fake/*
export PATH="$HOME/fake:$PATH"
cd ~/apps && tar -xzf /dist/prime-core-*.tar.gz && cd prime-* || exit 1
C="$PWD/layer/bin/prime-core"
ck "Core runs with only python3"                 "$C status"
ck "no add-ons before the collection"            "$C list | grep -q 'No portable add-ons'"
ck "collection install needs agreement"          "! $C addon install-collection /dist/prime-addons-*.tar.gz"
ck "collection installs, checksum verified"      "$C addon install-collection /dist/prime-addons-*.tar.gz --yes >~/collection.out; s=\$?; cat ~/collection.out; [ \$s = 0 ] && grep -q 'Checksum: matches' ~/collection.out"
ck "all five add-ons listed"                     "[ \$($C list | grep -cE '^(ai|coding|creator|gaming|student) \\(') = 5 ]"
ck "nothing enabled by installing"               "[ ! -e ~/.config/prime/addons ]"
for a in ai coding creator gaming student; do
    ck "$a validates"                            "$C validate $a"
done
ck "status shows versions"                       "$C addon status | grep -qE 'gaming +[0-9]'"
ck "info states dependencies and what enabling does" "$C addon info creator | grep -q 'Dependencies:' && $C addon info creator | grep -q 'The add-on says enabling it:'"
ck "package translation for this distribution"   "$C plan blender github-cli | grep -qE '^(sudo )?(pacman|apt-get|dnf|zypper) '"
ck "student setting changes and is checked"      "$C addon config student focus_minutes 30 && ! $C addon config student focus_minutes 1"
ck "template: launcher"                          "$C create hello --command echo hi && [ \"\$($C run hello start)\" = hi ]"
ck "template: file-action"                       "$C create viewer --template file-action --command echo && $C run viewer open /tmp/a.txt | grep -qx '/tmp/a.txt'"
ck "template: workflow"                          "$C create flow --template workflow && $C test flow | grep -q 'start:'"
E="$PWD/examples/addons/open-in-studio"
ck "example validates"                           "$C validate $E"
ck "example dry run says it runs commands"      "$C test $E | grep -q 'Kind: RUNS COMMANDS'"
ck "example packs"                               "$C pack $E -o ~/dist | grep -q open-in-studio-1.0.0.tar.gz"
ck "pack is reproducible"                        "$C pack $E -o ~/dist2 && [ \"\$(sha256sum < ~/dist/open-in-studio-1.0.0.tar.gz)\" = \"\$(sha256sum < ~/dist2/open-in-studio-1.0.0.tar.gz)\" ]"
ck "install refuses without agreement"           "! $C addon install ~/dist/open-in-studio-1.0.0.tar.gz"
ck "command add-on needs --allow-commands"      "$C addon install ~/dist/open-in-studio-1.0.0.tar.gz --yes 2>&1 | grep -q 'run again with --allow-commands' && [ ! -e ~/.config/prime/addons.d/open-in-studio ]"
ck "install shows the summary and installs"      "$C addon install ~/dist/open-in-studio-1.0.0.tar.gz --yes --allow-commands > ~/install.out && grep -q 'File-manager action' ~/install.out && [ -f ~/.config/prime/addons.d/open-in-studio/portable.json ]"
Q="$PWD/examples/addons/quick-apps"
ck "portable example installs with no flag"      "$C pack $Q -o ~/dist && $C addon install ~/dist/quick-apps-1.0.0.tar.gz --yes > ~/quick.out && grep -q '^Kind: portable add-on' ~/quick.out && $C addon remove quick-apps --yes"
ck "enable adds Nemo, Open with and app-menu"    "$C addon enable open-in-studio && [ -f ~/.local/share/nemo/actions/prime-addon-open-in-studio--open.nemo_action ] && [ -f ~/.local/share/applications/prime-addon-open-in-studio--open-open.desktop ] && [ -f ~/.local/share/applications/prime-addon-open-in-studio--menu-open.desktop ]"
ck "run --preview passes the file to Blender"    "$C run open-in-studio open ~/part.stl --preview | grep -q -- \"-- \$HOME/part.stl\$\""
ck "disable removes every file it added"         "$C addon disable open-in-studio && [ -z \"\$(grep -rl 'for the add-on open-in-studio' ~/.local/share 2>/dev/null)\" ]"
ck "remove deletes it"                           "$C addon remove open-in-studio --yes && [ ! -e ~/.config/prime/addons.d/open-in-studio ]"
python3 - <<'PY'
import io, json, tarfile, pathlib
m = json.dumps({"version": 2, "name": "evil", "title": "E", "description": "E", "addon_version": "1",
                "core_api": 1, "actions": {"a": ["open", "files"]}}).encode()
buf = io.BytesIO()
with tarfile.open(fileobj=buf, mode="w:gz") as t:
    for name, data in (("evil/portable.json", m), ("evil/../../escape", b"x")):
        i = tarfile.TarInfo(name); i.size = len(data); t.addfile(i, io.BytesIO(data))
pathlib.Path.home().joinpath("evil.tar.gz").write_bytes(buf.getvalue())
conf = b"TITLE='E'#$(touch $HOME/PWNED)\nDESCRIPTION=\"E\"\n"
buf = io.BytesIO()
with tarfile.open(fileobj=buf, mode="w:gz") as t:
    for name, data in (("evil1/portable.json", m.replace(b'"evil"', b'"evil1"')), ("evil1/addon.conf", conf)):
        i = tarfile.TarInfo(name); i.size = len(data); t.addfile(i, io.BytesIO(data))
pathlib.Path.home().joinpath("evil1.tar.gz").write_bytes(buf.getvalue())
PY
ck "path traversal archive refused"              "! $C addon install ~/evil.tar.gz --yes && [ ! -e ~/.config/prime/addons.d/evil ] && [ ! -e ~/escape ]"
ck "addon.conf with code refused, nothing ran"   "! $C addon install ~/evil1.tar.gz --yes --allow-code && [ ! -e ~/.config/prime/addons.d/evil1 ] && [ ! -e ~/PWNED ]"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
INNER

total=0
for image in $IMAGES; do
    echo "== $image"
    case "$image" in
        arch*)            prep="pacman -Syu --noconfirm --needed --overwrite '*' python tar gzip >/dev/null" ;;   # a throwaway container: whole upgrade, no partial one
        debian*|ubuntu*)  prep="apt-get update -qq >/dev/null && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends python3 >/dev/null" ;;
        fedora*)          prep="dnf -y -q install python3 tar gzip util-linux shadow-utils >/dev/null" ;;
        opensuse*)        prep="zypper -n -q install python3 tar gzip util-linux shadow >/dev/null" ;;
        *) echo "  SKIP  no recipe for $image"; continue ;;
    esac
    if docker run --rm -v "$DIST:/dist:ro" "$image" bash -c "
        set -e
        $prep
        useradd -m friend
        su friend -c 'bash /dist/lifecycle.sh'"; then
        echo "  -> $image passed"
    else
        echo "  -> $image FAILED"; total=$((total+1))
    fi
done
echo; [ $total = 0 ] && echo "ALL IMAGES PASSED" || echo "$total IMAGE(S) FAILED"; exit $total
