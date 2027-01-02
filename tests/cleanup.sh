# shellcheck shell=bash
# Deleting the temporary folder of a suite that ran a private desktop session (sourced by
# the Settings suites that use dbus-run-session). GTK starts helper services there, such
# as the document portal and GVfs, and they mount run/doc and run/gvfs inside the folder.
# They can outlive the session by a moment, and then `rm -rf` fails after every check has
# passed. Only programs whose XDG_RUNTIME_DIR is inside the folder are stopped, so the
# real desktop's own services are never touched.
#
#   . tests/cleanup.sh; tmp=$(mktemp -d); trap 'remove_test_dir "$tmp"' EXIT
#
# Takes a few seconds at most. The suite's checks decide its exit code, never this: a
# folder that still can't be deleted is reported, and the function returns 0.
remove_test_dir() {
    local dir="$1" pattern pass pid mount signal running
    case "$dir" in /*/*) ;; *) echo "CLEAN-UP: not deleting \"$dir\": not a temporary folder"; return 0 ;; esac
    pattern="^XDG_RUNTIME_DIR=$(sed 's/[][\.*^$+?(){}|]/\\&/g' <<<"$dir")(/|\$)"
    for pass in {1..50}; do
        signal=TERM; [ "$pass" -lt 20 ] || signal=KILL
        running=0
        # a service can start another one while it stops, so look again every time
        while IFS=/ read -r _ _ pid _; do
            running=1
            kill -s "$signal" "$pid" 2>/dev/null || true
        done < <(grep -lzE "$pattern" /proc/[0-9]*/environ 2>/dev/null || true)
        while read -r _ _ _ _ mount _; do
            case "$mount" in "$dir"/*)
                fusermount3 -uz "$mount" 2>/dev/null || fusermount -uz "$mount" 2>/dev/null ||
                    umount -l "$mount" 2>/dev/null || true ;;
            esac
        done < /proc/self/mountinfo
        rm -rf --one-file-system "$dir" 2>/dev/null || true
        # gone, and nothing is left that could make it again
        [ -e "$dir" ] || [ "$running" = 1 ] || return 0
        sleep .1
    done
    [ -e "$dir" ] || { echo "CLEAN-UP: a program this suite started in $dir is still running"; return 0; }
    echo "CLEAN-UP: $dir could not be deleted. The checks above still decide this suite's result. What is left:"
    find "$dir" -xdev 2>&1 | head -5 | sed 's/^/    /' || true
    return 0
}
