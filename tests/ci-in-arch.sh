#!/usr/bin/env bash
# Run a desktop test inside Arch, the system Prime ships on, from any Linux with docker.
# CI runners are Ubuntu, whose GTK and libadwaita are years older than Arch's: the
# Settings GUI suites are meant for the versions Prime really runs with.
#
#   tests/ci-in-arch.sh --prepare           build the test image once (about 2 minutes)
#   tests/ci-in-arch.sh <command…>          run one command in this checkout, as a normal user
#
# Each run starts from a fresh container with a copy of the checkout (its git history and
# its tracked and new files, not ignored ones); nothing is kept.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${PRIME_CI_IMAGE:-prime-ci-arch:local}"
PACKAGES=(python python-gobject python-cairo gtk3 gtk4 libadwaita gtk-layer-shell
          xorg-server-xvfb xorg-xauth shellcheck jq lua fd papirus-icon-theme rsync xdotool
          at-spi2-core git sudo which diffutils sway swaync grim xdg-utils
          sound-theme-freedesktop)

if [ "${1:-}" = --prepare ]; then
    name="prime-ci-prepare-$$"
    trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
    docker run -d --name "$name" archlinux:latest sleep infinity >/dev/null
    # the base image leaves out locale data and has no system language, as an installed
    # Arch has; the Language & Region suite reads both through a real sign-in
    docker exec "$name" sed -i '/^NoExtract/d' /etc/pacman.conf
    docker exec "$name" pacman -Syu --noconfirm --needed "${PACKAGES[@]}" >/dev/null
    docker exec "$name" pacman -S --noconfirm glibc >/dev/null
    docker exec "$name" bash -c 'echo en_US.UTF-8 UTF-8 > /etc/locale.gen && locale-gen >/dev/null && echo LANG=en_US.UTF-8 > /etc/locale.conf'
    # the GUI self-tests want a handful of installed apps to list
    docker exec "$name" bash -c 'useradd -m tester && mkdir -p ~tester/.local/share/applications &&
        for a in Files Browser Terminal Store Settings Editor Music; do
            printf "[Desktop Entry]\nType=Application\nName=%s\nExec=true\nIcon=utilities-terminal\n" "$a" \
                > ~tester/.local/share/applications/test-$a.desktop
        done && chown -R tester: ~tester'
    docker commit "$name" "$IMAGE" >/dev/null
    echo "built $IMAGE"
    exit 0
fi

[ $# -gt 0 ] || { echo "usage: $0 --prepare | <command…>" >&2; exit 2; }
docker image inspect "$IMAGE" >/dev/null 2>&1 || "$0" --prepare
# unconfined seccomp: the backup suites mount small tmpfs "drives" in a user namespace
docker run --rm --security-opt seccomp=unconfined --security-opt apparmor=unconfined \
    -v "$REPO":/src:ro "$IMAGE" \
    su - tester -c 'mkdir ~/src && cd /src &&
        { git -c safe.directory=/src ls-files -z -c -o --exclude-standard; printf ".git\\0"; } |
            tar --null -T - -cf - | tar -xf - -C ~/src && git config --global --add safe.directory "*" &&
        cd ~/src && exec bash -c "$0"' "$*"
