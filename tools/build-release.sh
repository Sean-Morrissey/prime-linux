#!/usr/bin/env bash
# tools/build-release.sh — the release artifacts, from the committed revision only.
#
#   tools/build-release.sh VERSION OUTDIR                 e.g. 2026.12.3-rc.6 /tmp/release
#   tools/build-release.sh --from v2026.12.3-rc.5 VERSION OUTDIR
#                                                         also an incremental desktop bundle
#   tools/build-release.sh --allow-dirty VERSION OUTDIR   tolerate uncommitted changes (testing
#                                                         only; they are still left out)
#
# Everything comes from `git archive` / `git bundle` of HEAD, never from the working
# tree, so the same commit gives the same tarballs on any machine with the same git
# and zlib (docs/RELEASE.md → Release artifacts). OUTDIR must be empty or new and
# outside the checkout. Nothing is signed here: the owner signs the tag and
# SHA256SUMS afterwards (docs/RELEASE.md → Signing the artifacts).
#
#   prime-core-VERSION.pyz               Core preview without extraction
#   prime-release-keys.asc              public verification key for portable users
#   prime-planner-VERSION.html           offline app planner
#   prime-core-VERSION.tar.gz            portable Core (tools/package-core.sh)
#   prime-addons-VERSION.tar.gz          the official add-on collection (tools/package-core.sh)
#   prime-addon-toolkit-VERSION.tar.gz   add-on developer docs, schema, examples, shell helpers
#   prime-desktop-VERSION.tar.gz         the Prime desktop tree as installed (no tests, tools, CI, audits)
#   prime-desktop-VERSION.bundle         git bundle of the release history, for the signed-update path
#   prime-desktop-VERSION-from-TAG.bundle  with --from: only what is new since TAG
#   prime-linux-VERSION-source.tar.gz    the complete source (git archive)
#   INSTALL.md, RECOVERY.md              copied from docs/ when the commit has them
#   SHA256SUMS-uncompressed              sha256 of each .tar.gz's decompressed stream, as NAME.tar
#                                        (the same on any zlib; a rebuild compares against it)
#   SHA256SUMS                           every file above
set -euo pipefail
umask 022
cd "$(dirname "$(readlink -f "$0")")/.."
REPO=$PWD
usage() { sed -n '4,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
allow_dirty=0 from=""
while [ $# -gt 0 ]; do
    case $1 in
        --allow-dirty) allow_dirty=1; shift ;;
        --from) from=${2:?--from needs a tag}; shift 2 ;;
        -h|--help) usage ;;
        -*) echo "build-release.sh: unknown option $1" >&2; usage ;;
        *) break ;;
    esac
done
[ $# -eq 2 ] || usage
version=${1#v} out=$2
tag="v$version"
die() { echo "build-release.sh: $*" >&2; exit 1; }
warn() { echo "build-release.sh: WARNING: $*" >&2; }
[[ $version =~ ^20[0-9]{2}\.(0[1-9]|1[0-2])\.[0-9]+(-rc\.[0-9]+)?$ ]] ||
    die "VERSION must look like 2026.12.3 or 2026.12.3-rc.6 (got $1)"

# ── the committed revision, and only that ────────────────────────────────────
commit=$(git rev-parse --verify "HEAD^{commit}")
if [ -n "$(git status --porcelain --untracked-files=normal)" ]; then
    [ $allow_dirty = 1 ] || die "the checkout has uncommitted or untracked files; commit them (artifacts come from HEAD only) or pass --allow-dirty to test"
    warn "uncommitted changes are present and are NOT in the artifacts (built from $commit)"
fi
python3 tools/check-distribution.py . "$commit" >/dev/null ||
    die "tools/check-distribution.py blocks $commit; nothing was built"
mkdir -p "$out"
out=$(cd "$out" && pwd)
case "$out/" in "$REPO/"*) die "OUTDIR must be outside the checkout ($REPO)" ;; esac
[ -z "$(ls -A "$out")" ] || die "$out is not empty; give a new or empty folder"
stage=$(mktemp -d "$out/.build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
archive() { # archive NAME PREFIX PATHSPEC... — deterministic tar.gz of HEAD
    local name=$1 prefix=$2; shift 2
    git archive --format=tar.gz --prefix="$prefix" -o "$stage/$name" "$commit" -- "$@"
}

# ── 1–2. Core and the official collection: tools/package-core.sh decides ─────
bash tools/package-core.sh "$stage/core" "$version" >/dev/null
mv "$stage/core/prime-core-$version.tar.gz" "$stage/core/prime-addons-$version.tar.gz" "$stage/"
mv "$stage/core/prime-core-$version.pyz" "$stage/core/prime-planner-$version.html" "$stage/"
rm -rf "$stage/core"

# ── 3. the add-on developer toolkit: what a developer needs beyond Core ──────
# Core itself holds the commands (create --template, validate, test, pack) and
# the templates; this adds the guides, the schema, worked examples and the shell
# helpers Prime Desktop add-ons use.
toolkit=(LICENSE docs/ADDON-DEVELOPMENT.md docs/CORE.md docs/COMPATIBILITY.md docs/PACKS.md
         docs/CONTEXT-ACTIONS.md docs/schemas/prime-addon-manifest.schema.json examples/addons
         layer/addons/_lib)
archive "prime-addon-toolkit-$version.tar.gz" "prime-addon-toolkit-$version/" "${toolkit[@]}"

# ── 4. the desktop tree as installed, and its git bundle ─────────────────────
# Everything install.sh and the installed desktop use; left out are the parts only
# developers use: the test suites (tests/e2e stays: `prime-doctor --tests` runs
# it), release tools, CI and the audit archive.
mapfile -t desktop < <(
    git ls-tree --name-only "$commit" | grep -vxE '\.github|tests|tools|docs'
    git ls-tree --name-only "$commit" docs/ | grep -vxF docs/audits
    echo tests/e2e)
archive "prime-desktop-$version.tar.gz" "prime-linux/" "${desktop[@]}"
# install.sh and prime-update work on a git checkout, so the installable and
# updatable form is the bundle: the release commit with its history, the signed
# tag once the owner has made it, and the earlier release tags it contains.
refs=()
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    [ "$(git rev-parse "$tag^{commit}")" = "$commit" ] || die "$tag exists but is not HEAD ($commit)"
    [ "$(git cat-file -t "refs/tags/$tag")" = tag ] || die "$tag is not an annotated (signed) tag"
    refs+=("refs/tags/$tag")
else
    warn "no tag $tag yet: the desktop bundle carries HEAD only and cannot pass the signed-update check; sign the tag, then build again"
    refs+=(HEAD)
fi
mapfile -t older < <(git tag --merged "$commit" --list 'v*' | grep -vxF "$tag" | LC_ALL=C sort)
for t in "${older[@]}"; do refs+=("refs/tags/$t"); done
git -c pack.threads=1 bundle create "$stage/prime-desktop-$version.bundle" "${refs[@]}" 2>/dev/null
if [ -n "$from" ]; then
    git merge-base --is-ancestor "$from" "$commit" || die "--from $from is not an ancestor of HEAD"
    git -c pack.threads=1 bundle create "$stage/prime-desktop-$version-from-$from.bundle" \
        "${refs[0]}" "^$from" 2>/dev/null
fi

# ── 5. the complete source ───────────────────────────────────────────────────
archive "prime-linux-$version-source.tar.gz" "prime-linux-$version/" .

# ── 6–7. the instructions that go beside the downloads ──────────────────────
git show "$commit:layer/system/release/release-keys.asc" > "$stage/prime-release-keys.asc"
for doc in INSTALL.md RECOVERY.md; do
    if git cat-file -e "$commit:docs/$doc" 2>/dev/null; then
        git show "$commit:docs/$doc" > "$stage/$doc"
    else
        warn "docs/$doc is not in $commit; $doc is missing from the release"
    fi
done
# The compressed bytes depend on the zlib git links (zlib and zlib-ng differ); the
# tar inside does not. SHA256SUMS covers this file, so its signature covers it too.
( cd "$stage" && for f in $(LC_ALL=C find . -maxdepth 1 -type f -name '*.tar.gz' -printf '%P\n' | LC_ALL=C sort); do
      printf '%s  %s\n' "$(gzip -dc -- "$f" | sha256sum | cut -d' ' -f1)" "${f%.gz}"
  done > SHA256SUMS-uncompressed )
( cd "$stage" && LC_ALL=C find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%P\n' | LC_ALL=C sort |
    xargs -d '\n' sha256sum -- > SHA256SUMS )
chmod 644 "$stage"/*
mv "$stage"/* "$out/"
echo "Prime Linux $version built from $commit in $out:"
( cd "$out" && LC_ALL=C ls -l --time-style=+ | awk 'NR > 1 { printf "  %10s  %s\n", $5, $NF }' )
