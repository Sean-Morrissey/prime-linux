#!/usr/bin/env bash
# Build matching portable archives from the committed tree. No install step.
# The same commit always gives the same uncompressed tar (git archive is
# deterministic); the .tar.gz bytes match only with the same git and zlib, so a
# rebuild is compared with `gzip -dc FILE | sha256sum` (docs/INSTALL.md).
# What goes in each archive is listed once, in layer/lib/prime_core_files.py
# (CORE_ARCHIVE and ADDONS_ARCHIVE), which `prime-core remove-core` also uses.
#
#   bash tools/package-core.sh OUTPUT_DIRECTORY            names carry the commit (prime-<12 hex>)
#   bash tools/package-core.sh OUTPUT_DIRECTORY VERSION    release file names (prime-core-VERSION…),
#                                                          for tools/build-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?usage: bash tools/package-core.sh OUTPUT_DIRECTORY [RELEASE_VERSION]}
release=${2:-}
commit=$(git rev-parse HEAD)
stamp=${commit:0:12}
# the add-on collection's own version, from the committed collection.json
version=$(git show "$commit:layer/addons/collection.json" | python3 -c 'import json, sys; print(json.load(sys.stdin)["version"])')
# paths() <LIST> — one of the archive lists from the committed prime_core_files.py
paths() {
    git show "$commit:layer/lib/prime_core_files.py" | python3 -c '
import ast, sys
for node in ast.parse(sys.stdin.read()).body:
    if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == sys.argv[1]:
        print("\n".join(p.rstrip("/") for p in ast.literal_eval(node.value)))' "$1"
}
mapfile -t core < <(paths CORE_ARCHIVE)
mapfile -t addons < <(paths ADDONS_ARCHIVE)
[ ${#core[@]} -gt 0 ] && [ ${#addons[@]} -gt 0 ] || { echo "package-core.sh: no archive lists in prime_core_files.py" >&2; exit 1; }
mkdir -p "$out"
stage=$(mktemp -d "$out/.core.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
# Both archives unpack into one prime-<commit> folder, so Core finds the collection
# beside it (and `addon install-collection` accepts only that folder name).
prefix="prime-$stamp/"
if [ -n "$release" ]; then
    core_name="prime-core-$release" addons_name="prime-addons-$release" sums="SHA256SUMS-core-$release"
else
    core_name="prime-core-$stamp" addons_name="prime-addons-$version-$stamp" sums="SHA256SUMS-$stamp"
fi
git archive --format=tar.gz --prefix="$prefix" -o "$stage/$core_name.tar.gz" "$commit" -- "${core[@]}"
git archive --format=tar.gz --prefix="$prefix" -o "$stage/$addons_name.tar.gz" "$commit" -- "${addons[@]}"
git show "$commit:tools/build-portable.py" | python3 -I -B - "$commit" "$stage" "${release:-$stamp}"
(
    cd "$stage"
    sha256sum -- *.tar.gz *.pyz *.html > "$sums"
)
mv "$stage"/* "$out/"
printf 'Core and add-ons %s built from %s in %s\n' "$version" "$commit" "$out"
