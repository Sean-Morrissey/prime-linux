#!/usr/bin/env bash
# Build matching portable archives from the committed tree. No install step.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?usage: bash tools/package-core.sh OUTPUT_DIRECTORY}
commit=$(git rev-parse HEAD)
stamp=${commit:0:12}
mkdir -p "$out"
stage=$(mktemp -d "$out/.core.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
prefix="prime-$stamp/"
git archive --format=tar.gz --prefix="$prefix" -o "$stage/prime-core-$stamp.tar.gz" "$commit" -- \
    LICENSE docs/CORE.md docs/COMPATIBILITY.md layer/bin/prime-core layer/lib/prime_apps.py layer/lib/prime_modules.py \
    layer/lib/prime_distro.py layer/lib/prime_roles.py layer/lib/prime_core_files.py layer/lib/prime_catalogue.json
git archive --format=tar.gz --prefix="$prefix" -o "$stage/prime-addons-$stamp.tar.gz" "$commit" -- \
    docs/PACKS.md layer/addons
(
    cd "$stage"
    sha256sum -- *.tar.gz > "SHA256SUMS-$stamp"
)
mv "$stage"/* "$out/"
printf 'Core and add-ons built from %s in %s\n' "$commit" "$out"
