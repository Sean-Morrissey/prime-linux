#!/usr/bin/env bash
# Read-only check for public stable delivery. The caller supplies an independently
# trusted previous stable commit. Never execute programs from the candidate.
# --lost-key=FINGERPRINT: only for the first release after the previous stable's one
# key was lost (docs/RELEASE.md). Leaves out the check with that key, and nothing else.
set -euo pipefail
repo="${1:?usage: check-beta.sh REPO TRUSTED_STABLE_COMMIT CANDIDATE_TAG [--lost-key=FINGERPRINT]}"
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
revisions=("$base" "$target")
if [ $# -gt 3 ]; then
    [ $# = 4 ] && [[ "$4" =~ ^--lost-key=[0-9A-F]{40}$ ]] || fail "The fourth argument can only be --lost-key=FINGERPRINT."
    lost="${4#*=}"
    listed() { git_repo show "$1:$keys" | gpg --homedir "$tmp" --batch --show-keys --with-colons 2>/dev/null | awk -F: '$1 == "pub" {p=1} $1 == "fpr" && p {print $10; p=0}'; }
    [ "$(listed "$base")" = "$lost" ] || fail "That is not the one key the trusted stable release has."
    ! grep -qx "$lost" <<<"$(listed "$target")" || fail "The candidate still trusts the lost key."
    echo "WARNING: NOT checked with the previous stable's key ($lost), which was given as lost." >&2
    echo "WARNING: every computer that already has Prime will REFUSE $tag until it is moved by hand: docs/INSTALL.md, \"Moving a computer to the new release key\"." >&2
    revisions=("$target")
fi
for revision in "${revisions[@]}"; do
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
[ $# = 3 ] || echo "Existing computers must be moved by hand: the previous stable's key was left out."
echo "Stable ancestry, signatures and graphical entry points passed for $tag ($target)."
