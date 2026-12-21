#!/usr/bin/env bash
# Build matching portable archives from the committed tree. No install step.
# The same commit always gives byte-identical archives (git archive is
# deterministic), so anyone can rebuild them and compare SHA256SUMS.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?usage: bash tools/package-core.sh OUTPUT_DIRECTORY}
commit=$(git rev-parse HEAD)
stamp=${commit:0:12}
# the add-on collection's own version, from the committed collection.json
version=$(git show "$commit:layer/addons/collection.json" | python3 -c 'import json, sys; print(json.load(sys.stdin)["version"])')
mkdir -p "$out"
stage=$(mktemp -d "$out/.core.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
prefix="prime-$stamp/"
git archive --format=tar.gz --prefix="$prefix" -o "$stage/prime-core-$stamp.tar.gz" "$commit" -- \
    LICENSE docs/CORE.md docs/ADDON-DEVELOPMENT.md docs/schemas examples/addons \
    layer/bin/prime-core layer/lib/prime_apps.py layer/lib/prime_modules.py \
    layer/lib/prime_addon_kit.py layer/lib/prime_addon_cli.py
git archive --format=tar.gz --prefix="$prefix" -o "$stage/prime-addons-$version-$stamp.tar.gz" "$commit" -- \
    docs/PACKS.md layer/addons
(
    cd "$stage"
    sha256sum -- *.tar.gz > "SHA256SUMS-$stamp"
)
mv "$stage"/* "$out/"
printf 'Core and add-ons %s built from %s in %s\n' "$version" "$commit" "$out"
