#!/usr/bin/env bash
# D62: bar items redraw on events instead of re-running a program every second.
# Safe anywhere: fake playerctl/pactl and a fake Hyprland socket; nothing touches the real session.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
W="$REPO/layer/bin/prime-bar-watch"
CFG="$REPO/layer/default/waybar/config.jsonc"
fail=0
ck() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; PIDS=()
trap 'for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; rm -rf "$T"' EXIT

# status command: counts its runs, prints the current fake state as bar JSON
cat > "$T/status" <<'EOF'
#!/usr/bin/env bash
echo x >> "$T/runs"
s="$(cat "$T/state" 2>/dev/null)"
printf '{"text":"%s"}\n' "$s"
EOF
chmod +x "$T/status"; export T
runs() { [ -f "$T/runs" ] && wc -l < "$T/runs" || echo 0; }
lines() { wc -l < "$1"; }
stop_all() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done; PIDS=(); }
wait_for() { for _ in $(seq 60); do eval "$1" && return 0; sleep 0.1; done; return 1; }

# fake event tools: they print a line whenever $T/<name>.fifo gets one
mkdir -p "$T/bin"
for tool in playerctl pactl; do
    mkfifo "$T/$tool.fifo"
    printf '#!/usr/bin/env bash\nexec 3<>"%s"\nwhile read -r l <&3; do echo "$l"; done\n' "$T/$tool.fifo" > "$T/bin/$tool"
    chmod +x "$T/bin/$tool"
done

echo "== idle: runs once, then nothing"
: > "$T/runs"; echo a > "$T/state"
PATH="$T/bin:$PATH" "$W" --on mpris -- "$T/status" > "$T/out1" & PIDS+=($!)
ck "first state printed"                  "wait_for '[ \$(lines $T/out1) -ge 1 ]'"
sleep 3
ck "no re-runs while nothing happens"     "[ \$(runs) = 1 ]"

echo "== an event redraws once; unchanged output isn't repeated"
echo b > "$T/state"; echo "spotify Playing x y" > "$T/playerctl.fifo"
ck "new state printed after an event"     "wait_for 'grep -q \"\\\"b\\\"\" $T/out1'"
for _ in 1 2 3 4 5; do echo "same" > "$T/playerctl.fifo"; done
sleep 1
ck "a burst of events runs it few times"  "[ \$(runs) -le 4 ]"
ck "same output not printed twice"        "[ \$(lines $T/out1) = 2 ]"

stop_all
echo "== pulse: only output-device events count"
: > "$T/runs"
PATH="$T/bin:$PATH" "$W" --on pulse -- "$T/status" > "$T/out2" & PIDS+=($!)
wait_for '[ $(runs) -ge 1 ]'
echo "Event 'change' on sink-input #12" > "$T/pactl.fifo"; echo "Event 'new' on client #3" > "$T/pactl.fifo"; sleep 1
ck "app streams and clients ignored"      "[ \$(runs) = 1 ]"
echo c > "$T/state"; echo "Event 'change' on sink #56" > "$T/pactl.fifo"
ck "volume change redraws"                "wait_for 'grep -q \"\\\"c\\\"\" $T/out2'"

stop_all
echo "== file: appears/disappears without starting programs between"
: > "$T/runs"; rm -f "$T/flag"; : > "$T/state"
"$W" --on "file:$T/flag" --every-shown 1 -- "$T/status" > "$T/out3" & PIDS+=($!)
wait_for '[ $(runs) -ge 1 ]'; sleep 2.5
ck "hidden item: no timer runs"           "[ \$(runs) = 1 ]"
echo rec > "$T/state"; touch "$T/flag"
ck "file appearing redraws"               "wait_for 'grep -q \"\\\"rec\\\"\" $T/out3'"
# shellcheck disable=SC2034  # read inside the ck string
n="$(runs)"; sleep 2.5
ck "shown item ticks (--every-shown)"     "[ \$(runs) -ge \$((n+2)) ]"
echo "" > "$T/state"; rm -f "$T/flag"
ck "file vanishing redraws"               "wait_for 'tail -1 $T/out3 | grep -qx \"{\\\"text\\\":\\\"\\\"}\"'"

stop_all
echo "== replacements, unrelated events and a missing parent"
mkdir "$T/flags"
: > "$T/runs"; echo initial > "$T/state"
"$W" --on "file:$T/flags/current" -- "$T/status" > "$T/changes" & PIDS+=($!)
wait_for 'grep -q initial "$T/changes"'
touch "$T/flags/other"; sleep .35
ck "sibling files do not cause redraws" "[ $(runs) = 1 ]"
echo changed > "$T/state"; mv "$T/flags/other" "$T/flags/current"
ck "a rename into place redraws" "wait_for 'grep -q changed $T/changes'"
mv "$T/flags" "$T/old"; mkdir "$T/flags"
echo recovered > "$T/state"; touch "$T/flags/current"
ck "a moved parent falls back to checking the new path" "wait_for 'grep -q recovered $T/changes'"

stop_all
echo "== hypr: only the named events count"
SIG=fake; mkdir -p "$T/rt/hypr/$SIG"
python3 - "$T/rt/hypr/$SIG/.socket2.sock" "$T/hypr.fifo" <<'EOF' & PIDS+=($!)
import os, socket, sys
os.mkfifo(sys.argv[2]); s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(1)
c, _ = s.accept()
with open(sys.argv[2]) as f:
    for line in f:
        c.sendall(line.encode())
EOF
wait_for "[ -S '$T/rt/hypr/$SIG/.socket2.sock' ]"
: > "$T/runs"
HYPRLAND_INSTANCE_SIGNATURE=$SIG XDG_RUNTIME_DIR="$T/rt" "$W" --on hypr:activelayout -- "$T/status" > "$T/out4" & PIDS+=($!)
wait_for '[ $(runs) -ge 1 ]'
exec 5>"$T/hypr.fifo"
echo "activewindow>>kitty,shell" >&5; echo "workspace>>2" >&5; sleep 1
ck "other Hyprland events ignored"        "[ \$(runs) = 1 ]"
echo de > "$T/state"; echo "activelayout>>at-keyboard,German" >&5
ck "layout switch redraws"                "wait_for 'grep -q \"\\\"de\\\"\" $T/out4'"
exec 5>&-

stop_all
echo "== a missing tool falls back to a slow timer"
: > "$T/runs"
mkdir -p "$T/nobin"; ln -sf "$(command -v bash)" "$T/nobin/bash"; ln -sf "$(command -v cat)" "$T/nobin/cat"
PATH="$T/nobin" "$W" --on mpris -- "$T/status" > "$T/out5" 2>/dev/null & p=$!; PIDS+=("$p")
sleep 5
ck "falls back (runs every ~2 s)"         "n=\$(runs); [ \$n -ge 2 ] && [ \$n -le 5 ]"

stop_all
echo "== a player quits without an event (playerctl stays silent): a shown item still corrects itself"
: > "$T/runs"; echo play > "$T/state"
PATH="$T/bin:$PATH" "$W" --on mpris --every-shown 1 -- "$T/status" > "$T/out6" & PIDS+=($!)
wait_for 'grep -q "\"play\"" '"$T/out6"
: > "$T/state"                                   # the player is gone; no event arrives
ck "shown item hides again without an event" "wait_for 'tail -1 $T/out6 | grep -qx \"{\\\"text\\\":\\\"\\\"}\"'"

stop_all
echo "== a status command that fails is tried again soon"
cat > "$T/flaky" <<'EOS'
#!/usr/bin/env bash
echo x >> "$T/flaky-runs"
[ "$(wc -l < "$T/flaky-runs")" -ge 2 ] || exit 1
echo '{"text":"ok"}'
EOS
chmod +x "$T/flaky"; rm -f "$T/flaky-runs"
"$W" --on "file:$T/never" -- "$T/flaky" > "$T/out7" & PIDS+=($!)
ck "failed first run retried within a few seconds" "wait_for 'grep -q ok $T/out7'"

stop_all
echo "== a failed command must sleep until retry even if its normal timer expired"
cat > "$T/error" <<'EOS'
#!/usr/bin/bash
echo x >> "$T/errors"
echo '{"text":"waiting"}'
exit 1
EOS
chmod +x "$T/error"
"$W" --every 60 --every-shown 1 -- "$T/error" > "$T/err-out" & p=$!; PIDS+=("$p")
wait_for 'grep -q waiting "$T/err-out"'
sleep 1.1
start_cpu=$(cut -d' ' -f1 "/proc/$p/schedstat")
sleep .5
end_cpu=$(cut -d' ' -f1 "/proc/$p/schedstat")
ck "no busy wait during retry (under 100 ms of CPU in half a second)" "[ $((end_cpu-start_cpu)) -lt 100000000 ]"
ck "the pending retry still runs" "wait_for '[ \$(wc -l < $T/errors) -ge 2 ]'"
stop_all
ck "invalid periodic intervals are refused" '(for interval in -1 nan infinity bad; do
    timeout 1 "$W" --every "$interval" -- true; [ $? = 2 ] || exit 1
done)'

stop_all
echo "== stops cleanly, and takes its event tool with it"
PATH="$T/bin:$PATH" "$W" --on mpris -- "$T/status" > /dev/null & p=$!
wait_for "pgrep -P $p -f playerctl >/dev/null"
child="$(pgrep -P "$p" -f playerctl | head -1)"
kill -TERM "$p"; wait "$p" 2>/dev/null
ck "watcher stopped on TERM"              "! kill -0 $p"
ck "its playerctl stopped too"            "wait_for '! kill -0 $child 2>/dev/null'"

echo "== the default bar uses it"
for m in custom/media custom/mediaPlay custom/mediaPrev custom/mediaNext custom/audio custom/recording custom/keyboard; do
    ck "$m: event-driven, no interval, restarts if it dies, has a safety timer" \
       "python3 -c 'import json,re,sys;t=open(\"$CFG\").read();t=re.sub(r\"^\\s*//.*\$\",\"\",t,flags=re.M);c=json.loads(re.sub(r\",(\\s*[}\\]])\",r\"\\1\",t));m=c[\"$m\"];e=m[\"exec\"];sys.exit(0 if \"prime-bar-watch\" in e and \"interval\" not in m and m.get(\"restart-interval\") and \"--every \" in e and (\"--on mpris\" not in e or \"--every-shown\" in e) else 1)'"
done

echo; [ $fail = 0 ] && echo "bar watch: all passed" || echo "bar watch: $fail failed"
[ $fail = 0 ]
