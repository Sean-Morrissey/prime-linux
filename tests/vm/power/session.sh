#!/usr/bin/env bash
# Inside the guest: holds one real logind session (the ssh login that runs this)
# with sway headless, and hypridle on the hypridle.conf Settings writes. Commands
# dropped in ~/ctl/ run inside this session:
#   ~/ctl/restart   restart the desktop (sway, hypridle; any lock ends)
#   ~/ctl/run       a shell command, its output to ~/ctl/out
set -u
XDG_RUNTIME_DIR=/run/user/$(id -u)
export XDG_RUNTIME_DIR WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
export PRIME_NO_SCREENSAVER=1          # the screen saver is its own part; straight to hyprlock
echo "$XDG_SESSION_ID" > ~/ctl/session
start() {
    pkill -x hyprlock; pkill -x hypridle; pkill -x sway; sleep 1
    rm -f "$XDG_RUNTIME_DIR"/wayland-*
    sway -c /dev/null >~/ctl/sway.log 2>&1 &
    for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/wayland-1" ] && break; sleep .2; done
    export WAYLAND_DISPLAY=wayland-1
    echo "$WAYLAND_DISPLAY" > ~/ctl/display
    hypridle -c ~/.config/hypr/hypridle.conf >~/ctl/hypridle.log 2>&1 &
    sleep 1; date +%s > ~/ctl/started
}
start
while :; do
    if [ -e ~/ctl/restart ]; then rm -f ~/ctl/restart; start; fi
    if [ -e ~/ctl/run ]; then bash ~/ctl/run > ~/ctl/out.tmp 2>&1; echo "rc=$?" >> ~/ctl/out.tmp; rm -f ~/ctl/run; mv ~/ctl/out.tmp ~/ctl/out; fi
    sleep .2
done
