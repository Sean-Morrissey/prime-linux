#!/usr/bin/env bash
# tests/check-release-artifacts.sh — tools/build-release.sh makes the release
# artifacts from the committed revision, the same bytes twice (and the same
# uncompressed tar, which is what a rebuild on another zlib compares), and each one is
# safe to unpack, laid out as documented, free of the author's personal details
# and covered by SHA256SUMS. Then the packaged Core runs from its unpacked archive,
# outside the checkout, in a throwaway home: status, list, plan, create, validate,
# run --preview, installing the packed quick-apps example and remove-core --yes.
# Refusals (an uncommitted change, OUTDIR inside the checkout or not empty) are
# checked in a throwaway clone. Everything is written under one temp folder.
#
#   bash tests/check-release-artifacts.sh      (the release gate runs it in its sandbox)
#
# The personal-details scan uses the author's private patterns like
# tests/check-portable.sh: PRIME_AUTHOR_PATTERNS (or ~/.config/prime/author-patterns.json).
# Without them it prints "SKIP  author", which the gate refuses.
set -u
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/prime-release-artifacts.XXXXXX")"
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
V=2026.12.3-rc.99          # a version no tag will have
fail=0
ck() { if ( eval "$2" ) >"$T/ck.out" 2>&1; then echo "  PASS  $1"
       else echo "  FAIL  $1"; tail -8 "$T/ck.out" | sed 's/^/          | /'; fail=$((fail+1)); fi; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null   # never the developer's git settings
git_t() { git -c user.name=t -c user.email=t@t.invalid -c commit.gpgsign=false "$@"; }

before="$(git -C "$REPO" status --porcelain --untracked-files=normal)"
echo "== build twice, from the commit"
dirty=()
if [ -n "$(git -C "$REPO" status --porcelain --untracked-files=normal)" ]; then
    echo "  NOTE  this checkout has uncommitted changes; building HEAD with --allow-dirty (they stay out)"
    dirty=(--allow-dirty)
fi
ck "build 1"                                   "bash '$REPO/tools/build-release.sh' ${dirty[*]} $V '$T/a'"
ck "build 2 (with an incremental bundle too)"  "bash '$REPO/tools/build-release.sh' ${dirty[*]} --from \$(git -C '$REPO' describe --tags --abbrev=0 --match 'v*' HEAD^) $V '$T/b'"
expected="prime-release-keys.asc prime-core-$V.pyz prime-planner-$V.html prime-core-$V.tar.gz prime-addons-$V.tar.gz prime-addon-toolkit-$V.tar.gz prime-desktop-$V.tar.gz prime-desktop-$V.bundle prime-linux-$V-source.tar.gz SHA256SUMS-uncompressed SHA256SUMS"
ck "standalone verification key matches the committed public key" "cmp '$T/a/prime-release-keys.asc' <(git -C '$REPO' show HEAD:layer/system/release/release-keys.asc)"
ck "every artifact is there"                   "for f in $expected; do [ -s '$T/a/'\$f ] || { echo \"missing \$f\"; exit 1; }; done"
for d in INSTALL.md RECOVERY.md; do
    if git -C "$REPO" cat-file -e "HEAD:docs/$d" 2>/dev/null; then
        ck "$d is copied from docs/"           "cmp '$T/a/$d' <(git -C '$REPO' show HEAD:docs/$d)"
    else
        ck "$d absent from the commit: absent from the release" "[ ! -e '$T/a/$d' ]"
    fi
done
ck "the same commit gives the same bytes"      "for f in \$(cd '$T/a' && ls | grep -vx SHA256SUMS); do cmp '$T/a/'\$f '$T/b/'\$f || exit 1; done"
# Across machines only the uncompressed tar is stable (zlib and zlib-ng compress
# differently), so that is what docs/INSTALL.md compares and what is published.
ck "the same commit gives the same uncompressed tar" "cd '$T/a' && for f in *.tar.gz; do [ \"\$(gzip -dc \$f | sha256sum)\" = \"\$(gzip -dc '$T/b/'\$f | sha256sum)\" ] || { echo \"differs: \$f\"; exit 1; }; done"
ck "SHA256SUMS-uncompressed: every .tar.gz, decompressed" "cd '$T/a' && [ \"\$(cut -c67- SHA256SUMS-uncompressed)\" = \"\$(ls *.tar.gz | LC_ALL=C sort | sed 's/\\.gz\$//')\" ] && while read -r sum name; do [ \"\$(gzip -dc \$name.gz | sha256sum | cut -d' ' -f1)\" = \"\$sum\" ] || { echo \"wrong: \$name\"; exit 1; }; done < SHA256SUMS-uncompressed"
ck "a package-core.sh rebuild pairs up, uncompressed (docs/INSTALL.md)" "bash '$REPO/tools/package-core.sh' '$T/pc' >/dev/null && for k in core addons; do r=\$(ls '$T'/pc/prime-\$k-*.tar.gz) && [ \"\$(gzip -dc \$r | sha256sum | cut -d' ' -f1)\" = \"\$(grep \" prime-\$k-$V.tar\$\" '$T/a/SHA256SUMS-uncompressed' | cut -d' ' -f1)\" ] || { echo \"no pair: \$k\"; exit 1; }; done"
ck "SHA256SUMS lists every file and verifies"  "cd '$T/a' && [ \"\$(cut -c67- SHA256SUMS | sort)\" = \"\$(ls | grep -vx SHA256SUMS | LC_ALL=C sort)\" ] && sha256sum -c --quiet SHA256SUMS"
ck "the incremental bundle holds only new history" "[ \$(stat -c %s '$T/b/'prime-desktop-$V-from-*.bundle) -le \$(stat -c %s '$T/b/prime-desktop-$V.bundle') ]"

echo "== each archive unpacks safely, laid out as documented"
cat > "$T/members.py" <<'PY'
import posixpath, sys, tarfile
path, top = sys.argv[1], sys.argv[2]
bad = []
with tarfile.open(path) as tar:
    for m in tar:
        name = m.name
        parts = name.split("/")
        if name.startswith("/") or ".." in parts:
            bad.append(f"unsafe path {name!r}")
        elif m.type == tarfile.XGLTYPE or name == "pax_global_header":
            continue   # git archive's commit id record, not a file
        elif parts[0] != top.rstrip("/"):
            bad.append(f"outside {top}: {name!r}")
        if m.issym() or m.islnk():
            target = m.linkname if m.islnk() else posixpath.normpath(posixpath.join(posixpath.dirname(name), m.linkname))
            if m.linkname.startswith("/") or not (target + "/").startswith(top.rstrip("/") + "/"):
                bad.append(f"link escapes: {name!r} -> {m.linkname!r}")
        if not (m.isfile() or m.isdir() or m.issym() or m.islnk()):
            bad.append(f"special file {name!r}")
        if m.mode & 0o6000:
            bad.append(f"setuid/setgid {name!r}")
print("\n".join(bad[:20]))
sys.exit(1 if bad else 0)
PY
unpack() { # unpack ARCHIVE TOP DIR — check members, then extract into an empty DIR
    python3 "$T/members.py" "$T/a/$1" "$2" && mkdir "$3" && tar -xzf "$T/a/$1" -C "$3" --no-same-owner &&
        [ "$(ls -A "$3")" = "${2%/}" ]
}
stamp=$(git -C "$REPO" rev-parse --short=12 HEAD)
ck "Core: safe members, one folder"            "unpack prime-core-$V.tar.gz prime-$stamp '$T/x-core'"
ck "add-ons: safe members, one folder"         "unpack prime-addons-$V.tar.gz prime-$stamp '$T/x-addons'"
ck "toolkit: safe members, one folder"         "unpack prime-addon-toolkit-$V.tar.gz prime-addon-toolkit-$V '$T/x-toolkit'"
ck "desktop: safe members, one folder"         "unpack prime-desktop-$V.tar.gz prime-linux '$T/x-desktop'"
ck "source: safe members, one folder"          "unpack prime-linux-$V-source.tar.gz prime-linux-$V '$T/x-source'"
C="$T/x-core/prime-$stamp" A="$T/x-addons/prime-$stamp" K="$T/x-toolkit/prime-addon-toolkit-$V" D="$T/x-desktop/prime-linux" S="$T/x-source/prime-linux-$V"
has() { for p in "${@:2}"; do [ -e "$1/$p" ] || { echo "missing $p"; return 1; }; done; }
hasnt() { for p in "${@:2}"; do [ ! -e "$1/$p" ] || { echo "unexpected $p"; return 1; }; done; }
ck "Core holds Core and nothing of the desktop" "has '$C' LICENSE layer/bin/prime-core layer/lib/prime_addon_kit.py docs/CORE.md docs/schemas examples/addons/quick-apps && hasnt '$C' install.sh layer/addons layer/bin/prime-update"
ck "add-ons hold the collection"               "has '$A' layer/addons/collection.json layer/addons/gaming/portable.json docs/PACKS.md && hasnt '$A' layer/bin"
ck "the two match the lists Core removes by"   "cd '$REPO' && python3 -c 'import sys; sys.path.insert(0, \"layer/lib\"); import prime_core_files as f; print(\"\\n\".join(f.CORE_ARCHIVE + f.ADDONS_ARCHIVE))' | while read -r p; do [ -e '$C/'\$p ] || [ -e '$A/'\$p ] || { echo \"missing \$p\"; exit 1; }; done"
ck "toolkit holds the guides, schema, examples and helpers" "has '$K' LICENSE docs/ADDON-DEVELOPMENT.md docs/PACKS.md docs/schemas/prime-addon-manifest.schema.json examples/addons/quick-apps/portable.json examples/addons/open-in-studio/portable.json layer/addons/_lib/pack.sh && hasnt '$K' layer/bin"
ck "desktop holds what install.sh uses"        "has '$D' install.sh boot.sh 'Install Prime Linux' layer/bin/prime-update layer/bin/prime-core layer/addons os/arch/packages.txt layer/system/release/release-keys.asc tests/e2e/run-all.sh"
ck "desktop leaves out tests, tools, CI and audits" "hasnt '$D' tools .github docs/audits tests/check-static.sh tests/fixtures"
ck "desktop keeps the executable bits"         "[ -x '$D/install.sh' ] && [ -x '$D/layer/bin/prime-update' ] && [ -x '$D/Install Prime Linux' ]"
ck "source is exactly the committed tree"      "[ \"\$(cd '$S' && find . \\( -type f -o -type l \\) -printf '%P\\n' | LC_ALL=C sort)\" = \"\$(git -C '$REPO' ls-tree -r --name-only HEAD | LC_ALL=C sort)\" ]"
ck "the desktop bundle clones to the release commit" "git clone -q '$T/a/prime-desktop-$V.bundle' '$T/clone' && [ \"\$(git -C '$T/clone' rev-parse HEAD)\" = \"\$(git -C '$REPO' rev-parse HEAD)\" ] && git -C '$T/clone' diff --quiet HEAD \$(git -C '$REPO' rev-parse HEAD^{tree})"
ck "the bundle keeps the earlier release tags" "for t in \$(git -C '$REPO' tag --merged HEAD --list 'v*'); do git -C '$T/clone' rev-parse -q --verify refs/tags/\$t >/dev/null || { echo \"no \$t\"; exit 1; }; done"

echo "== portable downloads"
cat > "$T/portable.py" <<'PYCODE'
from pathlib import Path
import base64, hashlib, json, os, subprocess, sys, zipfile
tree, version = Path(sys.argv[1]), sys.argv[2]
pyz = tree / f"prime-core-{version}.pyz"
with zipfile.ZipFile(pyz) as z:
    assert z.testzip() is None
    assert sorted(z.namelist()) == sorted(["__main__.py","prime_apps.py","prime_roles.py",
                                           "prime_catalogue.json","prime_distro.py","LICENSE"])
    z.extractall(tree.parent/"x-preview")
page = (tree/f"prime-planner-{version}.html").read_text()
code = page.split("<script>")[1].split("</script>")[0]
assert "script-src 'sha256-" + base64.b64encode(hashlib.sha256(code.encode()).digest()).decode() + "'" in page
assert "default-src 'none'" in page
targets=json.loads(code.split("const targets = ")[1].splitlines()[0].removesuffix(";"))
home = tree.parent/"empty-home"
home.mkdir()
def run(*args, rc=0):
    result = subprocess.run([sys.executable, "-I", pyz, *args], cwd=home,
        env=dict(HOME=str(home), PRIME_OS_ROOT=str(home), PATH="/usr/bin:/bin", LANG="C.UTF-8"),
        capture_output=True, text=True, timeout=10)
    assert result.returncode == rc, (args, result.stderr)
    return result.stdout
assert "Preview an app request" in run()
assert not json.loads(run("check", "--json"))["desktop_base"]
def commands(plan):
    return plan["setup"] + [plan["prefix"]+" "+plan["package"]]
assert run("plan","--flatpak","blender").splitlines()==commands(targets["other"]["apps"]["blender"])
assert targets["ubuntu"]["apps"]["firefox"]["source"]=="Flatpak"
assert commands(targets["debian"]["apps"]["firefox"])==["sudo apt-get install -- firefox-esr"]
for verb in ("install","addon","remove-core"):
    run(verb, rc=2)
assert not list(home.iterdir())
PYCODE
ck "portable preview and planner agree, work offline and leave the home untouched" "python3 -I '$T/portable.py' '$T/a' '$V'"

echo "== nothing personal in any archive"
# The gate's own author scan, on each unpacked tree that has shipped parts …
for tree in "$C" "$D"; do
    bash "$REPO/tests/check-portable.sh" "$tree" > "$T/portable.out" 2>&1; rc=$?
    grep -E '^  (SKIP|FAIL)' "$T/portable.out"
    ck "check-portable.sh passes on ${tree#"$T"/}" "[ $rc = 0 ]"
done
# … and the identity rule (first name fine; no full name, personal email or
# handle outside the repository address) on every text file of every archive.
cat > "$T/personal.py" <<'PY'
import importlib.util, json, os, re, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("ident", sys.argv[1])
ident = importlib.util.module_from_spec(spec); spec.loader.exec_module(ident)
if os.environ.get("PRIME_AUTHOR_RE") and not os.environ.get("PRIME_AUTHOR_PATTERNS"):
    print("  SKIP  author: PRIME_AUTHOR_RE alone can't tell a first name from a full one; set PRIME_AUTHOR_PATTERNS")
    sys.exit(0)
path = os.environ.get("PRIME_AUTHOR_PATTERNS") or os.path.join(os.environ.get("HOME", ""), ".config/prime/author-patterns.json")
env = {"PRIME_AUTHOR_PATTERNS": path}
if not ident.load_patterns(env):        # the same loader the metadata scan uses
    print("  SKIP  author patterns (set PRIME_AUTHOR_PATTERNS)")
    sys.exit(0)
# A first name alone is fine, so the "user-name" leak (first name and login) is
# left out; a full name still matches the surname pattern, an email or the
# handle their own.
leaks = json.loads(Path(path).read_text(encoding="utf-8"))["leaks"]
patterns = [re.compile(row[1]) for row in leaks if row[0] != "user-name"] or ident.load_patterns(env)
allowed = [re.compile(r"[A-Za-z0-9-]+/prime-linux(-archive)?\b", re.I),             # the repository's address
           re.compile(r"\d+\+[A-Za-z0-9-]+@users\.noreply\.github\.com", re.I)]   # the approved no-reply identity
hits, noted = [], []
for root in map(Path, sys.argv[2:]):
    for f in [root] if root.is_file() else sorted(root.rglob("*")):
        if not f.is_file() or f.is_symlink():
            continue
        data = f.read_bytes()
        if b"\0" in data[:8192]:
            continue
        for n, line in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
            rest = line
            for a in allowed:
                rest = a.sub(" ", rest)
            if any(p.search(rest) for p in patterns):
                where = f"{f.relative_to(root.parent)}:{n}"
                # The MIT copyright line names its holder; changing it is the owner's
                # decision (docs/RELEASE.md, Release artifacts). Reported, not hidden.
                if f.name == "LICENSE" and line.startswith("Copyright (c) "):
                    noted.append(where)
                else:
                    hits.append(where)
for where in sorted(set(noted)):
    print(f"  NOTE  copyright holder in {where} matches the author's patterns (owner's decision)")
for where in hits[:20]:
    print(f"  FAIL  personal details at {where}")   # the location only, never the text
print(f"  {'PASS' if not hits else 'FAIL'}  {len(hits)} personal-detail lines in the unpacked archives")
sys.exit(1 if hits else 0)
PY
python3 "$T/personal.py" "$REPO/tests/check-identity-metadata.py" "$T/x-core" "$T/x-addons" "$T/x-toolkit" "$T/x-desktop" "$T/x-source" "$T/x-preview" "$T/a/prime-planner-$V.html" "$T/a/INSTALL.md" "$T/a/RECOVERY.md" > "$T/personal.out" 2>&1; rc=$?
grep -E '^  (SKIP|NOTE|FAIL)' "$T/personal.out"
ck "no full name, personal email or handle in any archive" "[ $rc = 0 ] && ! grep -q '^  SKIP' '$T/personal.out'"

echo "== the packaged Core runs from its archive, outside the checkout"
H="$T/home"; W="$T/elsewhere"; mkdir -p "$H" "$W" "$T/fake"
cp -a "$C" "$W/" && cp -a "$A/." "$W/prime-$stamp/"
cp "$T/a/SHA256SUMS" "$T/a/prime-addons-$V.tar.gz" "$W/"
printf '#!/bin/sh\nexit 0\n' > "$T/fake/blender"; cp "$T/fake/blender" "$T/fake/nemo"; chmod +x "$T/fake"/*
P="$W/prime-$stamp/layer/bin/prime-core"
core() { ( cd "$W" && env -i PATH="$T/fake:/usr/bin:/bin" HOME="$H" XDG_RUNTIME_DIR="$H" USER=test LANG=C.UTF-8 \
           PYTHONDONTWRITEBYTECODE=1 PRIME_NONINTERACTIVE=1 "$P" "$@" ); }
ck "status"                                    "core status"
ck "list shows the five official add-ons"      "[ \$(core list | grep -cE '^(ai|coding|creator|gaming|student) \\(') = 5 ]"
ck "plan translates for this computer"         "core plan blender libreoffice | grep -qE '^(sudo )?(pacman|apt-get|dnf|zypper|flatpak) '"
ck "create"                                    "core create my-studio --command blender"
ck "validate"                                  "core validate my-studio"
ck "run --preview starts nothing"              "core run my-studio start --preview | grep -q blender"
ck "pack the quick-apps example"               "core pack '$W/prime-$stamp/examples/addons/quick-apps' -o '$T/packed' | grep -q 'quick-apps-.*\\.tar\\.gz'"
ck "install it: portable, no flag needed"      "core addon install '$T'/packed/quick-apps-*.tar.gz --yes > '$T/quick.out' && grep -q '^Kind: portable add-on' '$T/quick.out' && [ -f '$H/.config/prime/addons.d/quick-apps/portable.json' ]"
ck "the collection beside it verifies"         "core addon install-collection '$W/prime-addons-$V.tar.gz' --yes | grep -q 'Checksum: matches'"
ck "nothing was written into the checkout"     "[ \"\$(git -C '$REPO' status --porcelain --untracked-files=normal)\" = \"\$before\" ]"
ck "remove-core --yes removes the folder"      "core remove-core --yes && [ ! -e '$W/prime-$stamp' ]"
ck "personal add-ons stay"                     "[ -f '$H/.config/prime/addons.d/my-studio/portable.json' ]"

echo "== refusals"
git clone -q "$REPO" "$T/repo" 2>/dev/null && git -C "$T/repo" checkout -q --detach "$(git -C "$REPO" rev-parse HEAD)"
ck "an untracked file stops the build"         "touch '$T/repo/stray' && ! bash '$T/repo/tools/build-release.sh' $V '$T/r1' 2>'$T/err' && grep -q 'uncommitted or untracked' '$T/err' && { [ ! -e '$T/r1' ] || [ -z \"\$(ls -A '$T/r1')\" ]; }"
ck "--allow-dirty builds, without the change"  "echo changed >> '$T/repo/README.md' && bash '$T/repo/tools/build-release.sh' --allow-dirty $V '$T/r2' 2>'$T/err' && grep -q 'NOT in the artifacts' '$T/err' && cmp '$T/r2/prime-linux-$V-source.tar.gz' '$T/a/prime-linux-$V-source.tar.gz'"
git -C "$T/repo" checkout -q -- README.md; rm -f "$T/repo/stray"
ck "OUTDIR inside the checkout is refused"     "! bash '$T/repo/tools/build-release.sh' $V '$T/repo/out' 2>'$T/err' && grep -q 'outside the checkout' '$T/err'"
rm -rf "$T/repo/out"
ck "a non-empty OUTDIR is refused"             "mkdir -p '$T/r3' && touch '$T/r3/old' && ! bash '$T/repo/tools/build-release.sh' $V '$T/r3' 2>'$T/err' && grep -q 'not empty' '$T/err'"
ck "a malformed version is refused"            "! bash '$T/repo/tools/build-release.sh' 2026.13.1 '$T/r4' 2>'$T/err' && grep -q 'VERSION must look like' '$T/err'"

echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $((fail > 0))
