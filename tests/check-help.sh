#!/usr/bin/env bash
# tests/check-help.sh — "Get help" makes a report a helper can use, hides private
# things (tried with made-up ones), shows it before anything else, and never touches
# the clipboard until the person says so. Throwaway HOME; every tool it would run
# (health check, clipboard, network, screens) is a stand-in, so this computer's own
# details and clipboard are never read or changed.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; fail=0
T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
ck() { if ( eval "$2" ) >/dev/null 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
H="$T/home/alex"; B="$T/prime/layer/bin"; F="$T/fake"
mkdir -p "$H/.config/prime" "$B" "$F" "$T/run" "$T/prime/layer/addons/gaming"
cp "$REPO/layer/bin/prime-help" "$B/"; : > "$T/prime/layer/addons/gaming/addon.conf"
printf '# on\ngaming\nacme-client-work\n' > "$H/.config/prime/addons"
echo "OPENAI_API_KEY=sk-test-should-never-appear" > "$H/.config/prime/ai.key"
mkdir -p "$H/.local/state/prime/logs"; echo "log-line-private" > "$H/.local/state/prime/logs/install-1.log"

# made-up private things, one per line: <what must not appear><TAB><the line the health check prints>
cat > "$T/private" <<PRIVATE
$T/home	Theme: $H/.config/hypr/hyprland.conf
Tax return	Broken link: $H/Documents/Tax return 2025.pdf
2025.pdf	Broken link: $H/Documents/Tax return 2025.pdf
client-acme	Can't read '$H/Projects/client-acme/plan.md' here
divorce	Can't read ~/divorce-papers.odt
secretband	Bad file: $H/.config/prime/addons.d/secretband/menu.json
keepass-db	Bad file: ~/.config/keepass-db/db.kdbx
Holiday	Disk: /run/media/alex/Holiday USB is full
Oldlaptop	Mount failed: run-media-alex-Oldlaptop.mount
robin	Other account: /home/robin/Music
alex	Signed in as alex on tty1
Alex	Welcome back Alex!
testbox	Hostname: testbox
$(uname -n)	Name on the network is $(uname -n) today
CasaVerde	Joined CasaVerde 5G at 12:34:56
Cafe: Azul	Joined Cafe: Azul too
OtherNet	SSID: OtherNet
203.0.113.42	Address 203.0.113.42/24 up
2001:db8	Address 2001:db8::1f:42 up
fe80::	Address fe80::aa:bbff:fecc:ddee%wlan0 up
aa:bb:cc	Card aa:bb:cc:dd:ee:ff
AA-BB-CC	Card AA-BB-CC-DD-EE-FF
SN12345XYZ	Serial Number: SN12345XYZ
9f8e7d6c5b4a	machine 9f8e7d6c5b4a39281706f5e4d3c2b1a0
1b4e28ba	disk 1b4e28ba-2fa1-11d2-883f-0016d3cca427
sam.p@example.com	Mail to sam.p@example.com failed
example.com	Mail to someone@mail.example.com failed
hunter2	password: hunter2 is wrong
correct horse	WIFI_PASSPHRASE=correct horse battery
sk-test	found sk-test-abcdefgh1234
sk-other	Authorization: Bearer sk-other-abcdefgh1234
ghp_	used ghp_abcdefghij0123456789
AKIA	used AKIAABCDEFGHIJKLMNOP
eyJ	used eyJhbGciOi.eyJzdWIiOiIx.c2lnbmF0dXJl
s3cret	fetch https://bob:s3cret@example.org/x failed
tok123	fetch https://example.org/x?t=tok123 failed
c0ffee	bearer c0ffeec0ffee
PRIVATE
cut -f2 "$T/private" > "$T/lines"
cat > "$B/prime-doctor" <<EOF
#!/bin/sh
echo "doctor PANEL=[\${PRIME_PANEL:-}]" >> "$T/called"
printf '\033[32m✓ OK\033[0m         Graphics memory: 100 MB free\n'
echo "Panel setting: \$HOME/.config/prime/theme.conf"
cat "$T/lines"
# the header is split so the release scan for real keys doesn't trip on this made-up one
printf -- '-----BEGIN OPENSSH PRIV%s KEY-----\nTUlJRXZ\n-----END OPENSSH PRIV%s KEY-----\n' ATE ATE
EOF
printf '#!/bin/sh\necho "Firewall is on"\n' > "$B/prime-security"
printf '#!/bin/sh\necho "00:02.0 VGA compatible controller [0300]: Example GPU [1002:7590]"\n' > "$F/lspci"
printf '#!/bin/sh\nprintf "Monitor DP-1 (ID 0):\\n\\t1920x1080@60.00000 at 0x0\\n\\tdescription: Example Corp SCREENSERIAL9\\n\\tserial: SCREENSERIAL9\\n"\n' > "$F/hyprctl"
printf '#!/bin/sh\necho "Hyprland 0.57.2 built from branch x"\n' > "$F/Hyprland"
printf '#!/bin/sh\necho "802-3-ethernet:Wired"\necho "802-11-wireless:CasaVerde 5G"\necho "802-11-wireless:Cafe\\\\: Azul"\n' > "$F/nmcli"
printf '#!/bin/sh\necho journalctl >> "%s/called"; echo journal-private\n' "$T" > "$F/journalctl"
printf '#!/bin/sh\necho wl-copy >> "%s/clipcalls"; cat > "%s/clip"\n' "$T" "$T" > "$F/wl-copy"
for c in xclip xsel wl-paste; do printf '#!/bin/sh\necho %s >> "%s/clipcalls"\n' "$c" "$T" > "$F/$c"; done
for c in notify-send xdg-open sudo git; do printf '#!/bin/sh\nexit 1\n' > "$F/$c"; done
chmod +x "$F"/* "$B"/*
as_alex() { env -i HOME="$H" USER=alex LOGNAME=alex LANG=C.UTF-8 XDG_RUNTIME_DIR="$T/run" PATH="$F:/usr/bin:/bin" "$@"; }
reports() { find "$H" -maxdepth 1 -name 'prime-help-*.txt' | sort; }
no_clip() { [ ! -e "$T/clipcalls" ] && [ ! -e "$T/clip" ]; }

echo "== what is in it"
as_alex "$B/prime-help" --print > "$T/r" 2> "$T/err"
ck "it runs clean"                              "[ ! -s $T/err ]"
ck "says which Prime and system this is"        "grep -q '^== Prime' $T/r && grep -q '^== System' $T/r && grep -q '^kernel: ' $T/r && grep -q '^hyprland: Hyprland 0.57.2$' $T/r"
ck "has the health check and safety summary"    "grep -q 'OK .*Graphics memory: 100 MB free' $T/r && grep -q 'Firewall is on' $T/r"
ck "keeps what a helper needs: graphics card, screen size, desktop settings files, times" \
   "grep -q 'Example GPU \[1002:7590\]' $T/r && grep -q '1920x1080@60' $T/r && grep -q '~/.config/hypr/hyprland.conf' $T/r && grep -q '~/.config/prime/theme.conf' $T/r && grep -q '12:34:56' $T/r"
ck "Prime's add-ons by name, your own only counted" "grep -q '^add-ons: gaming (and 1 of your own)$' $T/r && ! grep -q acme $T/r"
ck "no logs are collected"                      "! grep -q 'log-line-private\|journal-private' $T/r && ! grep -q journalctl $T/called"
ck "no screen serial numbers or keys from files" "! grep -q 'SCREENSERIAL9\|should-never' $T/r"
ck "no colour codes (it's for pasting)"         "! grep -q \$'\\x1b' $T/r"

echo "== made-up private things"
while IFS=$'\t' read -r secret line; do
    ck "hidden: $secret" "grep -qF -- \"\$secret\" <<<\"\$line\" && ! grep -qF -- \"\$secret\" '$T/r'"
done < "$T/private"
ck "hidden: a private key block"                "! grep -q 'TUlJRXZ' $T/r"
ck "every line is still there, only its private part hidden" \
   "[ \$(grep -cE '^(Broken link|Joined|Address|Mail|Card|used|fetch)' $T/r) = \$(grep -cE '^(Broken link|Joined|Address|Mail|Card|used|fetch)' $T/lines) ]"

echo "== nothing is copied before you say so"
ck "--print doesn't touch the clipboard or save a file" "no_clip && [ -z \"\$(reports)\" ]"
as_alex PRIME_NO_PANEL=1 "$B/prime-help" > "$T/plain" 2>&1 </dev/null
R="$(reports | head -1)"
ck "it is saved, readable only by you"          "[ -n '$R' ] && [ \$(stat -c %a '$R') = 600 ]"
ck "it is shown, and says nothing was copied"   "grep -q '^== Health check' $T/plain && grep -q 'Nothing has been copied or sent' $T/plain"
ck "with nobody to ask, the clipboard is untouched" no_clip
rm -f "$H"/prime-help-*.txt
as_alex PRIME_PANEL=1 "$B/prime-help" > "$T/panel" 2>&1 </dev/null
R="$(reports | head -1)"
ck "Prime window: the whole report is shown, then the buttons" \
   "diff <(sed -n 's/^@text //p' $T/panel) '$R' && [ \$(grep -n '^@text' $T/panel | tail -1 | cut -d: -f1) -lt \$(grep -n '^@action Copy the report' $T/panel | cut -d: -f1) ]"
ck "Prime window: every line is one it understands" "! grep -vqE '^@(text|ok|note|step|action) ?' $T/panel"
ck "Prime window: the health check inside stays plain text" "tail -1 $T/called | grep -q 'PANEL=\[\]'"
ck "Prime window: the clipboard is untouched"   no_clip
if script -qec true /dev/null >/dev/null 2>&1; then
    in_tty() { rm -f "$H"/prime-help-*.txt; echo "$1" | as_alex TERM=dumb script -qec "'$B/prime-help'" /dev/null > "$T/tty" 2>&1; }
    in_tty n;  ck "terminal: asked, answered no: not copied"   "grep -q 'Copy it now' $T/tty && grep -q 'Not copied' $T/tty && no_clip"
    in_tty ""; ck "terminal: just Enter means no"              "grep -q 'Not copied' $T/tty && no_clip"
    in_tty y;  ck "terminal: yes copies exactly what was shown" "cmp '$T/clip' \"\$(reports | head -1)\""
    rm -f "$T/clip" "$T/clipcalls" "$H"/prime-help-*.txt
    as_alex PRIME_PANEL=1 "$B/prime-help" > "$T/panel" 2>&1 </dev/null; R="$(reports | head -1)"
else
    echo "  SKIP  the terminal question (no working 'script' here)"
fi
echo "secret" > "$H/notes.txt"; ln -s "$H/notes.txt" "$H/prime-help-link.txt"; echo x > "$T/prime-help-elsewhere.txt"
ck "Copy refuses anything that isn't a report" \
   "for f in $H/notes.txt $H/prime-help-link.txt $T/prime-help-elsewhere.txt; do as_alex $B/prime-help --copy \$f && exit 1; done; no_clip"
as_alex bash -c "$(sed -n 's/^@action Copy the report\t//p' "$T/panel")" > "$T/copied" 2>&1
ck "pressing Copy copies exactly what was shown" "cmp '$T/clip' '$R' && grep -q 'Report copied' $T/copied"

echo "== if the filter can't run, there is no report"
rm -f "$H"/prime-help-*.txt "$T/clip" "$T/clipcalls"; printf '#!/bin/sh\nexit 1\n' > "$F/python3"; chmod +x "$F/python3"
ck "--print fails and prints nothing"           "! as_alex $B/prime-help --print > $T/broken && [ ! -s $T/broken ]"
ck "nothing is saved, shown or copied"          "! as_alex PRIME_PANEL=1 $B/prime-help > $T/broken </dev/null && [ -z \"\$(reports)\" ] && ! grep -q '@text\|@action' $T/broken && no_clip"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $fail
