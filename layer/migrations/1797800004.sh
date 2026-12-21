#!/usr/bin/env bash
# Hide Blueman's second Bluetooth tray icon; the applet keeps answering pairing requests.
# Leaves the icon alone if the person switched it on themselves. Safe to run twice.
set -eu
# shellcheck source=../lib/blueman-tray.sh
. "${PRIME_LAYER:?}/lib/blueman-tray.sh"
prime_blueman_tray_hide >/dev/null
