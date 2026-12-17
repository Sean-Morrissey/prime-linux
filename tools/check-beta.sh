#!/usr/bin/env bash
# Read-only check for public stable delivery. The caller supplies an independently
# trusted previous stable commit. Never execute programs from the candidate.
set -euo pipefail
repo="${1:?usage: check-beta.sh REPO TRUSTED_STABLE_COMMIT CANDIDATE_TAG}"
base="${2:?trusted stable commit required}"
tag="${3:?candidate tag required}"
verify="$(dirname "$(readlink -f "$0")")/../layer/bin/prime-release-verify"
keys=layer/system/release/release-keys.asc
ref="refs/tags/$tag"
fail() { echo "Blocked — $*" >&2; exit 1; }
git_repo() { git -C "$repo" "$@"; }

[[ "$base" =~ ^[0-9a-f]{40}$ ]] && [ "$(git_repo rev-parse --verify refs/remotes/origin/stable)" = "$base" ] ||
    fail "The trusted commit must match the local origin/stable reference."
git check-ref-format "$ref" && [[ "$tag" == v* ]] || fail "Invalid release tag."
target="$(git_repo rev-parse --verify "$ref^{commit}")" || fail "Missing candidate tag."
[ "$target" != "$base" ] && git_repo merge-base --is-ancestor "$base" "$target" ||
    fail "The candidate must advance stable by fast-forward."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for revision in "$base" "$target"; do
    git_repo show "$revision:$keys" > "$tmp/keys" || fail "Missing release keys."
    PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$tmp/keys" "$verify" "$repo" "$target" "$tag" ||
        fail "The candidate tag must verify for existing users and new installations."
done
for file in 'Install Prime Linux' layer/bin/prime-release-verify install.sh; do
    [[ "$(git_repo ls-tree "$target" -- "$file")" == '100755 blob '* ]] ||
        fail "Missing executable $file."
done
git_repo show "$target:install.sh" > "$tmp/installer"
grep -Fq -- '--graphical)' "$tmp/installer" || fail "Missing graphical installation support."
python3 "$(dirname "$(readlink -f "$0")")/check-distribution.py" "$repo" "$target" || fail "Distribution exclusions failed."
echo "Stable ancestry, signatures and graphical entry points passed for $tag ($target)."
