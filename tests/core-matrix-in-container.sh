#!/usr/bin/env bash
# Prime Core distribution matrix: the PACKAGED Core and add-on archives
# (tools/package-core.sh, built from the committed HEAD and extracted outside the
# checkout) run the same requests in one disposable container per distribution.
# Needs docker and network access for the package downloads. Nothing touches this
# machine apart from a temporary folder and the containers, which are removed.
#
#   tests/core-matrix-in-container.sh              every distribution, in parallel
#   ONLY="debian fedora" tests/core-matrix-in-container.sh
#   KEEP=1 …                                       leave the containers running
#   WRITE_DOCS=1 …                                 regenerate docs/COMPATIBILITY.md
#
# Results: $OUT/results.tsv (distro, image, check, result, detail). Every check is
# pass, fail, not tested or pending integration. Exit status 1 if any check failed.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$(mktemp -d /tmp/prime-core-matrix.XXXXXX)}"
mkdir -p "$OUT/dist" "$OUT/cells"
echo "Evidence in $OUT"

# name | image | family | expected ID | expected `plan blender` (no sudo)
TARGETS=(
  "arch|archlinux:latest|arch|arch|pacman -S --needed -- blender"
  "cachyos|cachyos/cachyos:latest|arch|cachyos|pacman -S --needed -- blender"
  "debian|debian:stable-slim|debian|debian|apt-get install -- blender"
  "ubuntu|ubuntu:26.04|debian|ubuntu|apt-get install -- blender"
  "fedora|fedora:latest|fedora|fedora|dnf install -- blender"
  "leap|opensuse/leap:latest|suse|opensuse-leap|zypper install -- blender"
  "tumbleweed|opensuse/tumbleweed:latest|suse|opensuse-tumbleweed|zypper install -- blender"
  "alpine|alpine:latest||alpine|"
)

if [ -n "$(git -C "$REPO" status --porcelain -- layer docs tools tests)" ]; then
    echo "Note: uncommitted changes are NOT in the archives; the matrix tests HEAD $(git -C "$REPO" rev-parse --short HEAD)."
fi
bash "$REPO/tools/package-core.sh" "$OUT/dist" >/dev/null
stamp=$(git -C "$REPO" rev-parse HEAD | cut -c1-12)
( cd "$OUT/dist" && sha256sum -c --quiet "SHA256SUMS-$stamp" )
mkdir -p "$OUT/extract"
tar -xzf "$OUT/dist/prime-core-$stamp.tar.gz" -C "$OUT/extract"
tar -xzf "$(ls "$OUT/dist/"prime-addons-*"$stamp.tar.gz")" -C "$OUT/extract"
folder="prime-$stamp"

prep() {   # prep <family> : install Python (Core's one requirement), sudo and xdg-utils
    case $1 in
        arch)   echo 'pacman -Sy --noconfirm --needed python sudo xdg-utils >/dev/null' ;;
        debian) echo 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends python3 sudo xdg-utils >/dev/null' ;;
        fedora) echo 'dnf install -y -q python3 sudo xdg-utils shadow-utils >/dev/null' ;;
        suse)   echo 'zypper -n -q install python3 sudo xdg-utils shadow >/dev/null' ;;
        *)      echo 'apk add -q python3 bash xdg-utils shadow sudo' ;;
    esac
}
forget() {   # drop downloaded repository metadata, as on a never-refreshed system
    case $1 in
        arch)   echo 'rm -f /var/lib/pacman/sync/*.db' ;;
        debian) echo 'find /var/lib/apt/lists -maxdepth 1 -type f -name "*_Packages*" -delete' ;;
        fedora) echo 'dnf clean all >/dev/null' ;;
        suse)   echo 'zypper -n clean -a >/dev/null' ;;
        *)      echo true ;;
    esac
}
refresh() {
    case $1 in
        arch)   echo 'pacman -Sy >/dev/null' ;;
        debian) echo 'apt-get update -qq' ;;
        fedora) echo 'dnf makecache -q >/dev/null' ;;
        suse)   echo 'zypper -n -q refresh >/dev/null' ;;
        *)      echo true ;;
    esac
}

cell() {
    local name=$1 image=$2 family=$3 id=$4 plan=$5 c="prime-core-matrix-$1-$$" tsv="$OUT/cells/$1.tsv" log="$OUT/cells/$1.log"
    : >"$tsv"
    {
    record() { printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$image" "$1" "$2" "$3" >>"$tsv"; }
    if ! docker run -d --name "$c" "$image" tail -f /dev/null >/dev/null; then
        record container fail "could not start $image"; return 1
    fi
    # Each cell runs as a background subshell. Clean up on every exit, including
    # a failed copy, package refresh, network transition or truncated test run.
    if [ "${KEEP:-0}" != 1 ]; then
        cleanup_container=$c
        trap 'docker rm -f "$cleanup_container" >/dev/null 2>&1 || true' EXIT
    fi
    if ! docker exec "$c" sh -c "$(prep "$family") && useradd -m tester && useradd -m nosudo && chmod 755 /home/tester &&
            mkdir -p /etc/sudoers.d && echo 'tester ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/tester &&
            chmod 440 /etc/sudoers.d/tester"; then
        record container fail "preparing $image failed"; return 1
    fi
    record container pass "$(docker exec "$c" sh -c '. /etc/os-release; echo "$PRETTY_NAME; python $(python3 -V 2>&1 | cut -d" " -f2)"')"
    docker exec "$c" sh -c 'mkdir -p /usr/local/share /home/tester/Downloads && touch /home/tester/.matrix-start && chown -R tester: /home/tester'
    docker cp "$OUT/dist/prime-core-$stamp.pyz" "$c:/usr/local/share/prime-core.pyz"
    docker cp "$OUT/extract/$folder" "$c:/home/tester/Downloads/$folder" >/dev/null
    docker cp "$REPO/tests/core-matrix-cell.sh" "$c:/usr/local/bin/core-matrix-cell" >/dev/null
    docker exec "$c" sh -c "chown -R tester: /home/tester/Downloads && chmod 755 /usr/local/bin/core-matrix-cell"
    local as_tester=(docker exec -u tester -w /home/tester -e HOME=/home/tester -e EXPECT_ID="$id"
                     -e EXPECT_FAMILY="$family" -e EXPECT_PLAN="$plan" "$c" bash /usr/local/bin/core-matrix-cell)
    # Offline: no repository metadata and no network.
    docker exec "$c" sh -c "$(forget "$family")"
    docker network disconnect bridge "$c"
    "${as_tester[@]}" offline "/home/tester/Downloads/$folder" | while IFS=$'\t' read -r k r d; do record "$k" "$r" "$d"; done
    docker network connect bridge "$c"
    docker exec "$c" sh -c "$(refresh "$family")" || record refresh fail "refreshing repository metadata failed"
    "${as_tester[@]}" main "/home/tester/Downloads/$folder" | while IFS=$'\t' read -r k r d; do record "$k" "$r" "$d"; done
    } >"$log" 2>&1
}

names=() jobs=()
read -ra requested_names <<< "${ONLY:-}"
for requested in "${requested_names[@]}"; do
    found=0
    for target in "${TARGETS[@]}"; do
        [[ ${target%%|*} != "$requested" ]] || found=1
    done
    if (( ! found )); then echo "Unknown matrix target $requested" >&2; exit 2; fi
done
for target in "${TARGETS[@]}"; do
    IFS='|' read -r name image family id plan <<<"$target"
    [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $name "* ]] && continue
    cell "$name" "$image" "$family" "$id" "$plan" &
    jobs+=("$!")
    names+=("$name")
done
failed=0
for i in "${!jobs[@]}"; do
    if ! wait "${jobs[i]}"; then
        echo "  FAIL  ${names[i]} container checks stopped early. See $OUT/cells/${names[i]}.log"
        failed=1
    fi
done

printf 'distro\timage\tcheck\tresult\tdetail\n' >"$OUT/results.tsv"
for name in "${names[@]}"; do
    [ -f "$OUT/cells/$name.tsv" ] && cat "$OUT/cells/$name.tsv" >>"$OUT/results.tsv"
done
printf 'Built from %s\n' "$(git -C "$REPO" rev-parse HEAD)" >"$OUT/revision"
awk -F'\t' 'NR>1 {n[$4]++} END {for (k in n) printf "%s=%d ", k, n[k]; print ""}' "$OUT/results.tsv"
awk -F'\t' 'NR>1 && $4=="fail" {print "  FAIL  " $1 " " $3 ": " $5}' "$OUT/results.tsv"
python3 -B "$REPO/tools/core-compatibility.py" --verify "$OUT/results.tsv" "${names[@]}"
(( failed == 0 )) || exit 1
if [ "${WRITE_DOCS:-0}" = 1 ]; then
    python3 "$REPO/tools/core-compatibility.py" "$OUT/results.tsv" "$(git -C "$REPO" rev-parse --short HEAD)" \
        >"$REPO/docs/COMPATIBILITY.md"
    cp "$OUT/results.tsv" "$REPO/docs/compatibility.tsv"
    echo "Wrote docs/COMPATIBILITY.md and docs/compatibility.tsv"
fi
awk -F'\t' 'NR>1 && $4=="fail" {f=1} END {exit f}' "$OUT/results.tsv"
