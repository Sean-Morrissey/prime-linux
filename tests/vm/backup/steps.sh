#!/usr/bin/env bash
# One step of the backup proof, inside the disposable guest: bash steps.sh STEP
# Every check reads the real result (the drive's contents, inodes, mounts) and
# appends PASS/FAIL to ~/results.txt.
set -uo pipefail
pb=~/prime/layer/bin/prime-backup
ext=/run/media/tester/BackupDisk; fat=/run/media/tester/STICK
dest="Prime Backups/tester@prime-backup"
fails=0
check() {  # check "what it proves" command...
    local what=$1; shift
    if "$@" >/tmp/check.out 2>&1; then echo "PASS  $what" | tee -a ~/results.txt
    else echo "FAIL  $what" | tee -a ~/results.txt; sed 's/^/      /' /tmp/check.out | head -20; fails=$((fails + 1)); fi
}
mount_drive() {  # what the desktop does when a stick goes in: udisks2 mounts it under /run/media/$USER
    udisksctl mount -b "/dev/disk/by-label/$1" --no-user-interaction >/dev/null 2>&1 || true
    findmnt -n "/run/media/tester/$1" >/dev/null
}
field() { $pb status | python3 -c "import json,sys; print(json.load(sys.stdin)[sys.argv[1]])" "$1"; }
# shellcheck disable=SC2329  # called through check
forget_keeps() { $pb forget >/dev/null && test "$(field chosen)" = False && test -d "$fat/$dest/Latest"; }
n_backups() { $pb list | python3 -c "import json,sys; print(len(json.load(sys.stdin)))"; }
# shellcheck disable=SC2329  # called through check
same_files() {  # the backup holds exactly the home folder, minus what is left out on purpose
    diff -r --no-dereference -x .cache -x .local -x results.txt -x .bash_history -x .lesshst ~ "$1" >/dev/null
}
case "$1" in
plugged-in)
    for d in BackupDisk STICK; do
        for _ in $(seq 20); do [ -e "/dev/disk/by-label/$d" ] && break; sleep .5; done
        check "udisks2 mounts the $d stick under /run/media/tester, no password" mount_drive "$d"
    done
    check "Settings is offered both sticks and not the system disk" python3 -c "
import json,subprocess,sys
d={x['label']:x for x in json.loads(subprocess.check_output(['$pb','drives']))}
assert set(d)=={'BackupDisk','STICK'}, d
assert d['BackupDisk']['fstype']=='ext4' and d['BackupDisk']['versions'] and d['BackupDisk']['writable'], d
assert d['STICK']['fstype']=='exfat' and not d['STICK']['versions'], d"
    ;;
first-backups)
    empty=$(df --output=used -k "$ext" | tail -1)
    check "Choose BackupDisk" $pb choose "$ext"
    check "First backup finishes" $pb now
    check "It holds every file, the read-only folder and the symlink; not the cache" \
        same_files "$ext/$dest/$($pb list | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["name"])')"
    echo "second version" > ~/Documents/notes.txt; sleep 1.1
    check "Second backup finishes" $pb now
    check "Two backups on the drive" test "$(n_backups)" = 2
    check "An unchanged file is shared between them (hard link), so the second costs only what changed" python3 -c "
import json,os,subprocess
b=json.loads(subprocess.check_output(['$pb','list']))
a,z=(os.stat(x['path']+'/Documents/bulk/f7.bin').st_ino for x in b)
assert a==z
n,o=(open(x['path']+'/Documents/notes.txt').read() for x in b)
assert n=='second version\n' and o=='first version\n', (n,o)"
    used=$(( $(df --output=used -k "$ext" | tail -1) - empty ))
    files=$(du -sk --exclude=.cache --exclude=.local ~ | cut -f1)
    check "Both backups together take about one copy of the files ($((used / 1024)) MB for $((files / 1024)) MB)" \
        test "$used" -lt $((files * 5 / 4))
    ;;
start-slow)
    echo "third version" > ~/Documents/notes.txt
    for i in $(seq 1 400); do head -c 100000 /dev/urandom > ~/Documents/bulk/f"$i".bin; done
    (PATH=~/slowbin:$PATH nohup $pb now > ~/unplug.out 2>&1 &)
    for _ in $(seq 100); do [ -d "$ext/$dest/.in-progress/Documents/bulk" ] && [ "$(field percent)" -gt 0 ] 2>/dev/null && break; sleep .2; done
    echo "running at $(field percent)%"
    ;;
after-unplug)
    for _ in $(seq 150); do [ "$(field running)" = False ] && break; sleep .2; done
    check "The backup ends when the stick is pulled out" test "$(field running)" = False
    check "It says the drive was unplugged and the backups on it are untouched" \
        grep -q '"unplugged".*untouched' ~/unplug.out
    check "Settings shows the drive as not plugged in" test "$(field connected)" = False
    check "Back up now with the stick out says so, without a crash" sh -c "! $pb now | grep -q Traceback"
    ;;
after-replug)
    for _ in $(seq 40); do [ -e /dev/disk/by-label/BackupDisk ] && break; sleep .5; done
    check "The stick mounts again where it was" mount_drive BackupDisk
    check "It is recognised as the backup drive again" test "$(field connected)" = True
    check "Both earlier backups survived the unplug intact" python3 -c "
import json,subprocess
b=json.loads(subprocess.check_output(['$pb','list']))
assert len(b)==2, b
assert open(b[0]['path']+'/Documents/notes.txt').read()=='second version\n'
assert open(b[1]['path']+'/Documents/notes.txt').read()=='first version\n'"
    check "The next backup finishes and tidies the half-made one away" $pb now
    check "Three backups, no half-made one left" sh -c "test $(n_backups) = 3 && test ! -e '$ext/$dest/.in-progress'"
    check "The newest has the file as it is now" grep -qx "third version" "$($pb list | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["path"])')/Documents/notes.txt"
    ;;
exfat)
    check "Choose the exFAT stick" $pb choose "$fat"
    check "Backup to exFAT finishes" $pb now
    echo "fourth version" > ~/Documents/notes.txt; sleep 2.1
    check "A second one finishes too" $pb now
    check "exFAT keeps one copy, brought up to date" sh -c "test $(n_backups) = 1 && grep -qx 'fourth version' '$fat/$dest/Latest/Documents/notes.txt'"
    check "All 1200 files are on it" test "$(find "$fat/$dest/Latest/Documents/bulk" -type f | wc -l)" = 1200
    ;;
timer)
    check "The Prime session starts the hourly timer" sh -c 'systemctl --user daemon-reload && systemctl --user start prime-session.target && systemctl --user is-active prime-backup.timer'
    check "The timer's job runs, and skips a backup when the last was under an hour ago" sh -c \
        "systemctl --user start prime-backup.service && test \$($pb list | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))') = 1"
    python3 - <<'P'
import json, os, time
p = os.path.expanduser("~/.local/state/prime/backup-state.json")
s = json.load(open(p)); s["last"] = time.time() - 3700; json.dump(s, open(p, "w"))
P
    before=$(stat -c %Y "$fat/$dest/Latest")
    echo "fifth version" > ~/Documents/notes.txt; sleep 2.1
    check "Over an hour later the timer's job backs up by itself" sh -c \
        "systemctl --user start prime-backup.service && grep -qx 'fifth version' '$fat/$dest/Latest/Documents/notes.txt' && test \$(stat -c %Y '$fat/$dest/Latest') -gt $before"
    check "Switching automatic backups off stops the timer's job" sh -c \
        "$pb set-auto off >/dev/null && echo sixth > ~/Documents/notes.txt && python3 -c \"import json,os,time;p=os.path.expanduser('~/.local/state/prime/backup-state.json');s=json.load(open(p));s['last']=time.time()-3700;json.dump(s,open(p,'w'))\" && systemctl --user start prime-backup.service && grep -qx 'fifth version' '$fat/$dest/Latest/Documents/notes.txt'"
    $pb set-auto on >/dev/null
    ;;
after-reboot)
    for d in BackupDisk STICK; do mount_drive "$d" >/dev/null; done
    check "After a restart the exFAT stick is still the backup drive" sh -c "test $(field connected) = True && test $(field label) = STICK"
    check "The ext4 stick's three backups are still there" test "$(find "$ext/$dest" -mindepth 1 -maxdepth 1 -name '20*' | wc -l)" = 3
    check "After the restart the Prime session starts the timer again" sh -c 'systemctl --user start prime-session.target && systemctl --user is-active prime-backup.timer'
    check "Stop using this drive keeps the backups on it" forget_keeps
    ;;
esac
exit $((fails > 0))
