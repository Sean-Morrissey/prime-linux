#!/usr/bin/env bash
# The sound panel under the bar's volume icon (prime-sound-panel), against a fake
# pactl that keeps state the way PipeWire does: device labels, monitors never shown
# as devices, choosing an output moves what is playing, mute and the volume reach
# the device, a second click closes the panel, and prime-sound falls back to its
# list without GTK. The window itself is clicked for real in Xvfb.
#   bash tests/check-sound-panel.sh [screenshot-dir]
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
REPO=$PWD
tmp=$(mktemp -d)
trap 'pkill -f "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{bin,run,home}
pass=0; fail=0
ok() { echo "PASS  $1"; pass=$((pass+1)); }
no() { echo "FAIL  $1"; fail=$((fail+1)); }
ck() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else no "$1"; fi; }

cat > "$tmp/bin/pactl" <<'PA'
#!/usr/bin/python3
import json, os, sys
f = os.environ["FAKE_PULSE"]
st = json.load(open(f))
a = sys.argv[1:]
log = open(f + ".log", "a"); log.write(" ".join(a) + "\n")
def save(): json.dump(st, open(f, "w"))
def dev(kind, name):
    return next(d for d in st[kind] if d["name"] == name)
if a[:3] == ["-f", "json", "list"]:
    print(json.dumps(st[a[3].replace("-", "_")]))
elif a[0] == "get-default-sink": print(st["default_sink"])
elif a[0] == "get-default-source": print(st["default_source"])
elif a[0] == "set-default-sink": dev("sinks", a[1]); st["default_sink"] = a[1]; save()
elif a[0] == "set-default-source": dev("sources", a[1]); st["default_source"] = a[1]; save()
elif a[0] == "move-sink-input":
    s = next(x for x in st["sink_inputs"] if x["index"] == int(a[1]))
    s["sink"] = dev("sinks", a[2])["index"]; save()
elif a[0] in ("set-sink-mute", "set-source-mute"):
    d = dev("sinks" if "sink" in a[0] else "sources", a[1])
    d["mute"] = (not d["mute"]) if a[2] == "toggle" else a[2] in ("1", "yes", "true"); save()
elif a[0] in ("set-sink-volume", "set-source-volume"):
    d = dev("sinks" if "sink" in a[0] else "sources", a[1])
    v = round(int(a[2].rstrip("%")) * 65536 / 100)
    d["volume"] = {k: {"value": v} for k in d["volume"]}; save()
else: sys.exit(1)
PA
chmod +x "$tmp/bin/pactl"
printf '#!/bin/sh\necho "$*" >> "%s/pkill.log"\n' "$tmp" > "$tmp/bin/pkill"; chmod +x "$tmp/bin/pkill"
fresh() {
cat > "$tmp/pulse.json" <<'JS'
{"default_sink": "alsa_output.pci-0000_00_1f.3.analog-stereo",
 "default_source": "alsa_input.pci-0000_00_1f.3.analog-stereo",
 "sinks": [
  {"index": 1, "name": "alsa_output.pci-0000_00_1f.3.analog-stereo", "description": "Built-in Audio", "active_port": "analog-output-speaker", "mute": false, "volume": {"front-left": {"value": 32768}, "front-right": {"value": 32768}}},
  {"index": 2, "name": "bluez_output.AA_BB.1", "description": "Earbuds", "active_port": "", "mute": false, "volume": {"front-left": {"value": 45875}}},
  {"index": 3, "name": "alsa_output.pci-0000_01_00.1.hdmi-stereo", "description": "Monitor Audio", "active_port": "hdmi-output-0", "mute": false, "volume": {"front-left": {"value": 65536}}},
  {"index": 4, "name": "alsa_output.usb-x.analog-stereo", "description": "USB Headset", "active_port": "analog-output-headphones", "mute": false, "volume": {"mono": {"value": 0}}}],
 "sources": [
  {"index": 10, "name": "alsa_input.pci-0000_00_1f.3.analog-stereo", "description": "Built-in Microphone", "mute": false, "volume": {"mono": {"value": 26214}}},
  {"index": 11, "name": "alsa_output.pci-0000_00_1f.3.analog-stereo.monitor", "description": "Monitor of Built-in Audio", "class": "monitor", "mute": false, "volume": {"mono": {"value": 65536}}}],
 "sink_inputs": [{"index": 50, "sink": 1}, {"index": 51, "sink": 1}, {"index": 52, "sink": 3}]}
JS
: > "$tmp/pulse.json.log"
}
run() { env -i HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" XDG_RUNTIME_DIR="$tmp/run" \
        FAKE_PULSE="$tmp/pulse.json" LANG=C.UTF-8 "$@"; }
panel=layer/bin/prime-sound-panel
st() { run python3 -B "$panel" --state | python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

echo "── what the panel shows"
fresh
ck "parses"                                  "python3 -m py_compile $panel"
ck "Bluetooth output labelled"               "[ \"\$(st 'd[\"outputs\"][0][\"label\"]')\" = 'Bluetooth · Earbuds' ]"
ck "speakers keep their own name"            "st '[o[\"label\"] for o in d[\"outputs\"]]' | grep -q \"'Built-in Audio'\""
ck "headphones labelled"                     "st '[o[\"label\"] for o in d[\"outputs\"]]' | grep -q 'Headphones · USB Headset'"
ck "HDMI labelled as the screen"             "st '[o[\"label\"] for o in d[\"outputs\"]]' | grep -q 'Screen (HDMI) · Monitor Audio'"
ck "the playing output is ticked"            "[ \"\$(st '[o[\"name\"] for o in d[\"outputs\"] if o[\"current\"]]')\" = \"['alsa_output.pci-0000_00_1f.3.analog-stereo']\" ]"
ck "output level is 50%"                     "[ \"\$(st 'd[\"output\"][\"level\"]')\" = 50 ]"
ck "a monitor is never a microphone"         "[ \"\$(st 'len(d[\"mics\"])')\" = 1 ]"
ck "microphone level is 40%"                 "[ \"\$(st 'd[\"mic\"][\"level\"]')\" = 40 ]"

echo "── choosing an output (command line, like a click)"
run python3 -B "$panel" --output bluez_output.AA_BB.1
ck "default output switched"                 "grep -q '\"default_sink\": \"bluez_output.AA_BB.1\"' $tmp/pulse.json"
ck "what was playing moved with it"          "python3 -c \"import json; d=json.load(open('$tmp/pulse.json')); assert [s['sink'] for s in d['sink_inputs'] if s['index'] in (50,51)]==[2,2]\""
ck "a stream sent elsewhere on purpose stays" "python3 -c \"import json; d=json.load(open('$tmp/pulse.json')); assert next(s for s in d['sink_inputs'] if s['index']==52)['sink']==3\""
ck "the bar was told to redraw"              "grep -q RTMIN+8 $tmp/pkill.log"
ck "no output: usage, exit 2"                "run python3 -B $panel --output; [ \$? -eq 2 ]"

echo "── no sound devices at all"
python3 - "$tmp/pulse.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["sinks"] = []; d["sources"] = []; d["sink_inputs"] = []
json.dump(d, open(sys.argv[1], "w"))
PY
ck "empty is shown as no device, not a crash" "[ \"\$(st 'd[\"output\"][\"name\"]==\"\" and d[\"outputs\"]==[]')\" = True ]"

echo "── prime-sound falls back to the list without GTK"
fresh
mkdir -p "$tmp/nogtk"
cat > "$tmp/nogtk/prime-sound-panel" <<'SH'
#!/bin/sh
exit 1
SH
chmod +x "$tmp/nogtk/prime-sound-panel"
cp layer/bin/prime-sound "$tmp/nogtk/prime-sound"
printf '#!/bin/sh\necho ROFI >> "%s/rofi.log"\nexit 1\n' "$tmp" > "$tmp/nogtk/prime-rofi"; chmod +x "$tmp/nogtk/prime-rofi"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/notify-send"; chmod +x "$tmp/bin/notify-send"
run bash "$tmp/nogtk/prime-sound"
ck "list shown when the panel can't open"    "grep -q ROFI $tmp/rofi.log"
: > "$tmp/rofi.log"; chmod -x "$tmp/nogtk/prime-sound-panel"
run bash "$tmp/nogtk/prime-sound"
ck "…or is missing or broken"                 "grep -q ROFI $tmp/rofi.log"
chmod +x "$tmp/nogtk/prime-sound-panel"
: > "$tmp/rofi.log"
# shellcheck disable=SC2016  # $0 belongs to the stub
sed -i 's/exit 1/echo PANEL >> "$0.log"; exit 0/' "$tmp/nogtk/prime-sound-panel"
run bash "$tmp/nogtk/prime-sound"
ck "panel opened when it can"                "grep -q PANEL $tmp/nogtk/prime-sound-panel.log && ! grep -q ROFI $tmp/rofi.log"
run bash "$tmp/nogtk/prime-sound" --list
ck "--list still gives the plain list"       "grep -q ROFI $tmp/rofi.log"

echo "── the window, clicked for real (Xvfb)"
if command -v xvfb-run >/dev/null && python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" 2>/dev/null; then
    shots=${1:-$tmp/shots}; mkdir -p "$shots"
    gui() { run GDK_BACKEND=x11 GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 timeout 40 \
            xvfb-run -a -s "-screen 0 1280x900x24" python3 -B "$REPO/$panel" "$@"; }
    fresh
    gui --screenshot "$shots/sound-panel.png" >"$tmp/gui.out" 2>&1
    ck "panel opens and draws"               "[ -s $shots/sound-panel.png ]"
    ck "nothing changed just by opening"     "! grep -q '^set-\|^move-' $tmp/pulse.json.log"
    gui --screenshot "$shots/sound-panel-bluetooth.png" --click "Bluetooth · Earbuds" >"$tmp/gui.out" 2>&1
    ck "clicking Bluetooth plays through it" "grep -q '\"default_sink\": \"bluez_output.AA_BB.1\"' $tmp/pulse.json"
    ck "…and moved what was playing"         "grep -q '^move-sink-input 50 bluez_output.AA_BB.1' $tmp/pulse.json.log"
    gui --screenshot "$shots/sound-panel-muted.png" --click Mute >"$tmp/gui.out" 2>&1
    ck "Mute mutes the output"               "python3 -c \"import json; d=json.load(open('$tmp/pulse.json')); assert next(s for s in d['sinks'] if s['index']==2)['mute']\""
    ck "no missing buttons"                  "! grep -q 'no button labelled' $tmp/gui.out"
    # A second click on the icon closes the open panel instead of stacking another.
    run GDK_BACKEND=x11 GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 timeout 40 xvfb-run -a -s "-screen 0 1280x900x24" \
        bash -c "python3 -B '$REPO/$panel' & p=\$!; sleep 2; kill -0 \$p || echo NEVER-OPENED; python3 -B '$REPO/$panel'; sleep 1; if kill -0 \$p 2>/dev/null; then kill \$p; echo STILL; else echo CLOSED; fi" >"$tmp/toggle.out" 2>&1
    ck "second click closes the panel"       "grep -q CLOSED $tmp/toggle.out && ! grep -q NEVER-OPENED $tmp/toggle.out"
else
    echo "SKIP  window checks (no xvfb-run or GTK 3)"
fi

echo "── wiring"
ck "bar volume icon opens prime-sound"       "grep -A8 '\"custom/audio\"' layer/default/waybar/config.jsonc | grep -q 'on-click\": \"~/.local/share/prime-linux/layer/bin/prime-sound\"'"
ck "prime-sound opens the panel"             "grep -q 'prime-sound-panel' layer/bin/prime-sound"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
