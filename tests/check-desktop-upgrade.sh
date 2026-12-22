#!/usr/bin/env bash
# Exercise the published updater, then the installed draft, in a throwaway
# account. Only the local test origin gets a disposable tag and key.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
# v2026.10.0 is the baseline whose accounts get the desktop-upgrade migration. The
# D57 rewrite removed it from this history; its signed tag survives only in clones
# of the archived history (tests/recovery-in-container.sh brings it in with
# PRIME_LEGACY_BASE_REPO). Newer baselines (PRIME_UPGRADE_BASE) skip the checks
# that need that migration, and say why (docs/audits/rc6/recovery-coverage.md).
base="${PRIME_UPGRADE_BASE:-v2026.10.0}"
legacy=0; [ "$base" = v2026.10.0 ] && legacy=1
if [ "$legacy" = 1 ] && ! git -C "$repo" rev-parse -q --verify "refs/tags/$base" >/dev/null; then
    for s in "layout, Hyprland 0.57 and window-rule migrations" "pre-migration backup and single recovery point" \
             "restoring the pre-migration settings copy"; do
        echo "SKIP  $s (needs the signed v2026.10.0 baseline, which is not in this checkout: see docs/audits/rc6/recovery-coverage.md)"
    done
    exit 0
fi
T="$(mktemp -d)"
trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1 || true; rm -rf "$T"' EXIT
export HOME="$T/home" GNUPGHOME="$T/gpg" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_RUNTIME_DIR="$T/run"
export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
export PRIME_NO_PANEL=1 PRIME_NO_LIVE=1 PRIME_NO_GSETTINGS=1 GSETTINGS_BACKEND=memory
unset DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS PRIME_RELEASE_KEYS PRIME_UPDATE_PHASE2
mkdir -p -m700 "$T/bin" "$GNUPGHOME" "$T/run" "$HOME/.config/"{prime,hypr,waybar,systemd/user} "$HOME/.cache"
for tool in systemctl notify-send swaync-client; do ln -s /usr/bin/true "$T/bin/$tool"; done
export PATH="$T/bin:$PATH"
origin="$T/origin"
P="$XDG_DATA_HOME/prime-linux"; B="$P/layer/bin"
git clone -q --no-hardlinks "$repo" "$origin"
draft="$(git -C "$origin" rev-parse HEAD)"
git -C "$origin" switch -qc stable "$base"
git clone -q "$origin" "$P"
cd "$HOME"
"$repo/layer/bin/prime-release-verify" "$P" HEAD "$base"
if git -C "$origin" merge-base --is-ancestor "$base" "$draft" 2>/dev/null; then
    git -C "$origin" merge -q --ff-only "$draft"
else
    # no shared history (v2026.10.0 predates the D57 rewrite): the published branch
    # was started afresh, and the installed updater must follow it to a signed tag
    git -C "$origin" reset -q --hard "$draft"
fi
gpg --batch --quiet --passphrase '' --quick-generate-key 'Desktop trial <trial@prime.invalid>' ed25519 sign never
gpg --armor --export > "$T/trial.asc"
export PRIME_RELEASE_KEYS="$T/trial.asc"
git -C "$origin" -c user.name=Trial -c user.email=trial@prime.invalid tag -s -u trial@prime.invalid v-trial -m trial

cp "$P/layer/seed/hypr/hyprland.conf" .config/hypr/
touch .config/hypr/{hardware,addons,keyboard,monitors}.conf
echo 'bind = SUPER SHIFT, F12, exec, kitty' >> .config/hypr/hyprland.conf
echo '/* custom */' > .config/waybar/user.css
echo 'nemo' > .cache/nwg-dock-pinned
echo "VERSION=$base" > .config/prime/install.conf
echo '{"settings":{"dock_position":"right"}}' > .config/prime/settings.json
"$B/prime-migrate" --mark-all
sha256sum .config/hypr/hyprland.conf .config/waybar/user.css .cache/nwg-dock-pinned > "$T/custom"
update() { timeout 90 "$B/prime-update" --prime </dev/null > "$T/log" 2>&1; }
update || { tail -15 "$T/log"; exit 1; }
test "$(git -C "$P" rev-parse HEAD)" = "$draft"
"$B/prime-migrate" --pending
sha256sum -c "$T/custom"
jq -e '.settings.dock_position=="right"' .config/prime/settings.json
if [ "$legacy" = 1 ]; then
jq -e '.settings.window_layout=="tidy" and .settings.dock_position=="right"' .config/prime/settings.json
test -s .config/hypr/hyprland.lua      # made by the 0.57 migration
if grep -q 'float on, match:class .*' .config/prime/theme/hyprland.conf; then exit 1; fi
else echo "SKIP  layout, Hyprland 0.57 and window-rule migrations (only with the v2026.10.0 baseline; this run started from $base, see docs/audits/rc6/recovery-coverage.md)"; fi
grep -Fx "Exec=$B/prime-timetable" .local/share/applications/prime-timetable.desktop
echo "PASS  published updater keeps the layout and customizations"
if [ "$legacy" = 1 ]; then
backup=(.config-backups/desktop/*_before-desktop-upgrade.tar.gz)
test "${#backup[@]}" = 1 && test -s "${backup[0]}" || exit 1
tar -xOf "${backup[0]}" .config/prime/settings.json | jq -e '.settings.window_layout == null'
grep -qx nemo < <(tar -xOf "${backup[0]}" .cache/nwg-dock-pinned)
echo "PASS  pre-migration backup includes the original settings and pins"
update
test "$(find .config-backups/desktop -name '*before-desktop-upgrade*' | wc -l)" = 1
echo "PASS  repeated update leaves one recovery point"
else echo "SKIP  pre-migration backup and single recovery point (only with the v2026.10.0 baseline; this run started from $base, see docs/audits/rc6/recovery-coverage.md)"; fi
# Rehearse recovery using a later signed tag that restores the tested tree.
# Only the throwaway local origin gets the test change and the two tags.
release() {
    git -C "$origin" -c user.name=Trial -c user.email=trial@prime.invalid tag -s -u trial@prime.invalid "$1" -m "$1"
    update
    test "$(git -C "$P" rev-parse HEAD)" = "$(git -C "$origin" rev-parse HEAD)"
}
dock_size() { "$B/prime-dock" --args | awk 'next_size {print; exit} $0 == "-i" {next_size=1}'; }
original="$(dock_size)"
sed -i "s/size=$original ;;/size=40 ;;/" "$origin/layer/bin/prime-dock"
git -C "$origin" -c user.name=Trial -c user.email=trial@prime.invalid commit -qam 'Trial dock change'
release v-trial-change
test "$(dock_size)" = 40
git -C "$origin" -c user.name=Trial -c user.email=trial@prime.invalid revert --no-edit HEAD >/dev/null
release v-trial-recovery
test "$(dock_size)" = "$original"
test "$(git -C "$P" rev-parse 'HEAD^{tree}')" = "$(git -C "$P" rev-parse "$draft^{tree}")"
sha256sum -c "$T/custom"
echo "PASS  signed recovery restores the tested code and preserves preferences"
git -C "$origin" -c user.name=Trial -c user.email=trial@prime.invalid commit -qm unsigned --allow-empty
sha256sum .config/prime/{settings.json,migrations} > "$T/state"
if update; then echo "Unsigned update reported success"; exit 1; fi
grep -q "couldn't verify" "$T/log"
test "$(git -C "$P" rev-parse HEAD)" = "$(git -C "$P" rev-parse 'v-trial-recovery^{commit}')"
sha256sum -c "$T/state"
echo "PASS  unsigned follow-up stops before setup"

if [ "$legacy" = 1 ]; then
# Pick the old copy through the same menu path as Settings, then undo it.
cat > "$T/bin/rofi" <<'ROFI'
#!/bin/sh
awk '/before-desktop-upgrade/ { print NR-1; exit }'
ROFI
chmod +x "$T/bin/rofi"
echo firefox > .cache/nwg-dock-pinned
echo '/* newer */' > .config/waybar/user.css
echo 'new permissions' > .config/prime/capabilities.yaml
echo 'private' > .config/prime/ai.key
echo '{"settings":{"dock_position":"left","window_layout":"free"}}' > .config/prime/settings.json
sha256sum .config/waybar/user.css .cache/nwg-dock-pinned .config/prime/settings.json > "$T/newer"
"$B/prime-desktop-backup" restore
sha256sum -c "$T/custom"
jq -e '.settings.window_layout=="tidy" and .settings.dock_position=="right"' .config/prime/settings.json
"$B/prime-migrate" --pending
grep -qx 'new permissions' .config/prime/capabilities.yaml
grep -qx private .config/prime/ai.key
"$B/prime-settings" undo
sha256sum -c "$T/newer"
echo "PASS  old settings restore, migrate and undo without reverting permissions"
broken=.config-backups/desktop/20000101_000000_broken.tar.gz
head -c 64 "${backup[0]}" > "$broken"
if "$B/prime-settings" run restore_desktop '{"backup":"20000101_000000_broken"}' > "$T/error"; then exit 1; fi
grep -q 'damaged' "$T/error"
sha256sum -c "$T/newer"
echo "PASS  damaged backup leaves current settings untouched"
else echo "SKIP  restoring the pre-migration settings copy (only with the v2026.10.0 baseline; this run started from $base, see docs/audits/rc6/recovery-coverage.md)"; fi
