# shellcheck shell=bash
# What this computer is (sourced, not run): named tests that only read, and
# answer at once. prime-addon uses them for SUGGEST_WHEN (docs/PACKS.md); Welcome
# and the installer ask through `prime-addon detect` / `prime-addon suggest`.
# Needs nothing else sourced first, and is safe under `set -eu` (install.sh).
#
#   detect_test <test>    true or false, for one test:
#     laptop              a battery that powers this computer (not a mouse's)
#     gpu:amd gpu:intel gpu:nvidia   graphics from that maker (PCI vendor id)
#     gpu:discrete        a graphics card of its own, not just the chip's built-in
#                         graphics (the rule is at detect_discrete below)
#     vram:N              at least N GB of graphics memory, where the kernel says
#     printer camera bluetooth touchscreen vm
#     browser             a web browser is installed (prime-browser's list, or the
#                         default web browser)
#     app:<command|name.desktop|flatpak.id>   that app is installed
#   detect_list           every fixed test that is true, one per line
#   detect_when "<terms>" an addon.conf SUGGEST_WHEN: every term true, "a|b" = either
#   detect_summary        one plain line: "Laptop · AMD graphics · Bluetooth · camera"
#
# PRIME_DETECT="laptop gpu:discrete"  the true tests, instead of looking (tests)
# PRIME_SYS_ROOT=/dir                 read /dir instead of /sys (tests)

_DETECT_LAYER="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/../..")"
_DETECT_DONE=0
_DETECT_FACTS=""    # the quick fixed tests that are true, space-separated
_DETECT_VRAM=0      # largest graphics memory the kernel reports, in bytes
_DETECT_SLOW=""     # "printer=0 browser=1": the two that run a program, asked once

_det_sys() { printf '%s' "${PRIME_SYS_ROOT:-/sys}"; }
_det_read() { local v=""; [ -r "$1" ] && read -r v < "$1" 2>/dev/null; printf '%s' "$v"; }
_det_have() { command -v "$1" >/dev/null 2>&1; }

# The graphics devices: "vendor class address" per display-class PCI device
# (class 03xxxx), by vendor id — a name match finds "ati" in "Intel Corporation".
_det_gpus() {
    local d c
    for d in "$(_det_sys)"/bus/pci/devices/*; do
        c="$(_det_read "$d/class")"
        case "$c" in 0x03*) ;; *) continue ;; esac
        printf '%s %s %s\n' "$(_det_read "$d/vendor" | sed 's/^0x//')" "${c#0x}" "$(basename "$d")"
    done
    return 0
}

# gpu:discrete — a graphics card of its own. True when any of these holds:
#   1. NVIDIA graphics (10de): NVIDIA's PCI graphics are always a separate card.
#   2. AMD graphics (1002) that the kernel says has memory of its own: the amdgpu
#      driver names the memory's maker (mem_info_vram_vendor) only for a card, or
#      it reports more than 2 GiB (mem_info_vram_total). AMD's built-in graphics
#      report only the slice of system memory they borrow, 512 MB to 2 GB as set.
#   3. Intel graphics (8086) anywhere but 00:02.0: Intel's built-in graphics have
#      sat at that address for fifteen years; an Arc card is on its own bus.
#   4. Two or more graphics devices from AMD, Intel or NVIDIA: no computer has two
#      built-in ones, so one is a card (a hybrid laptop, or a desktop with the
#      CPU's graphics switched on).
# Virtual machines' graphics (QEMU, virtio, VMware, VirtualBox…) come from other
# vendor ids, so they are never a card; a real card passed through to one is.
detect_discrete() {
    local v c a n=0 d vram
    while read -r v c a; do
        [ -n "$v" ] || continue
        d="$(_det_sys)/bus/pci/devices/$a"
        case "$v" in
            10de) return 0 ;;
            1002) [ -e "$d/mem_info_vram_vendor" ] && return 0
                  vram="$(_det_read "$d/mem_info_vram_total")"
                  [[ "$vram" =~ ^[0-9]+$ ]] && [ "$vram" -gt 2147483648 ] && return 0 ;;
            8086) [[ "$a" == *:00:02.0 ]] || return 0 ;;
            *) continue ;;
        esac
        n=$((n+1))
    done < <(_det_gpus)
    [ "$n" -ge 2 ]
}

_det_laptop() {
    local d
    for d in "$(_det_sys)"/class/power_supply/*; do
        [ "$(_det_read "$d/type")" = Battery ] && [ "$(_det_read "$d/scope")" != Device ] && return 0
    done
    return 1
}
_det_usb_class() {   # _det_usb_class <hex> — a USB interface of that class
    local f
    for f in "$(_det_sys)"/bus/usb/devices/*/bInterfaceClass; do
        [ "$(_det_read "$f")" = "$1" ] && return 0
    done
    return 1
}
# A printer: one plugged in (USB interface class 07), or a print queue (`lpstat -v`).
# lpstat wakes the printing service, which takes a second, so it is asked only
# when the printing service's list of queues has something in it.
_det_printer() {
    _det_usb_class 07 && return 0
    [ -z "${PRIME_SYS_ROOT:-}" ] && [ -s /etc/cups/printers.conf ] && _det_have lpstat \
        && timeout 3 lpstat -v 2>/dev/null | grep -q '^device for '
}
_det_camera() {
    local d
    _det_usb_class 0e && return 0
    for d in "$(_det_sys)"/class/video4linux/video*; do [ -e "$d" ] && return 0; done
    return 1
}
_det_bluetooth() { local d; for d in "$(_det_sys)"/class/bluetooth/hci*; do [ -e "$d" ] && return 0; done; return 1; }
# Best effort: an input device that is "direct" (touch lands where you point,
# INPUT_PROP_DIRECT) and tracks several fingers (ABS_MT_POSITION_X, bit 53).
_det_touchscreen() {
    local d p abs
    for d in "$(_det_sys)"/class/input/input*; do
        p="$(_det_read "$d/properties")"; abs="$(_det_read "$d/capabilities/abs")"
        [[ "$p" =~ ^[0-9a-fA-F]+$ ]] && [ -n "$abs" ] || continue
        abs="${abs##* }"; [[ "$abs" =~ ^[0-9a-fA-F]{1,16}$ ]] || continue
        (( (16#$p & 2) && ((16#$abs >> 53) & 1) )) && return 0
    done
    return 1
}
_det_vm() {
    local s all
    s="$(_det_sys)/class/dmi/id"
    all="$(_det_read "$s/sys_vendor") $(_det_read "$s/product_name") $(_det_read "$s/board_vendor")"
    grep -qiE 'qemu|kvm|vmware|virtualbox|innotek|bochs|xen|parallels|virtual machine' <<<"$all" && return 0
    [ -z "${PRIME_SYS_ROOT:-}" ] && _det_have systemd-detect-virt && systemd-detect-virt -q --vm 2>/dev/null
}

# app:<x> — the same lookup as `prime-addon open`: a Flathub id is an installed
# Flatpak, a name ending .desktop is an app-list entry, anything else a command.
detect_app() {
    local x="$1" d dirs
    if [[ "$x" == *.desktop ]]; then
        IFS=: read -r -a dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
        for d in "${XDG_DATA_HOME:-$HOME/.local/share}" "${dirs[@]}" \
                 /var/lib/flatpak/exports/share "${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/exports/share"; do
            [ -n "$d" ] && [ -f "${d%/}/applications/$x" ] && return 0
        done
        return 1
    elif [[ "$x" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9_.-]+\.[A-Za-z0-9_-]+$ ]]; then
        # Even "flatpak info" can initialize a repository and caches in an
        # empty home. Read active deployments for the suggestion instead.
        for d in "${FLATPAK_USER_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/flatpak}" \
                 "${FLATPAK_SYSTEM_DIR:-/var/lib/flatpak}"; do
            [ -f "$d/app/$x/current/active/metadata" ] && return 0
        done
        # Extra installations can also publish their exports on the desktop.
        IFS=: read -r -a dirs <<<"${XDG_DATA_DIRS:-}"
        for d in "${dirs[@]}"; do
            [[ "$d" == */exports/share ]] && [ -f "$d/applications/$x.desktop" ] && return 0
        done
        return 1
    else
        _det_have "$x"
    fi
}
# a web browser: one prime-browser would start (its FALLBACK list), or the default one
_det_browser() {
    local b def
    for b in $(sed -n 's/^FALLBACK=(\(.*\))/\1/p' "$_DETECT_LAYER/bin/prime-browser" 2>/dev/null); do
        _det_have "$b" && return 0
    done
    _det_have xdg-settings || return 1
    def="$(timeout 3 xdg-settings get default-web-browser 2>/dev/null || true)"
    [ -n "$def" ] && [[ "$def" == *.desktop ]] && detect_app "$def"
}

_det_collect() {   # fills _DETECT_FACTS and _DETECT_VRAM once
    [ "$_DETECT_DONE" = 1 ] && return 0
    _DETECT_DONE=1
    local f=() v c a b
    _det_laptop && f+=(laptop)
    while read -r v c a; do
        case "$v" in 1002) f+=(gpu:amd) ;; 8086) f+=(gpu:intel) ;; 10de) f+=(gpu:nvidia) ;; esac
    done < <(_det_gpus)
    detect_discrete && f+=(gpu:discrete)
    for b in "$(_det_sys)"/class/drm/card*/device/mem_info_vram_total; do
        v="$(_det_read "$b")"
        [[ "$v" =~ ^[0-9]+$ ]] && [ "$v" -gt "$_DETECT_VRAM" ] && _DETECT_VRAM="$v"
    done
    _det_camera && f+=(camera)
    _det_bluetooth && f+=(bluetooth)
    _det_touchscreen && f+=(touchscreen)
    _det_vm && f+=(vm)
    _DETECT_FACTS=" $(printf '%s\n' "${f[@]}" | awk 'NF && !seen[$0]++' | paste -sd' ') "
    return 0
}

detect_test() {   # detect_test <test> — 0 if true
    local t="${1:-}" n w
    if [ -n "${PRIME_DETECT+set}" ]; then
        case "$t" in
            vram:*) n="${t#vram:}"; [[ "$n" =~ ^[0-9]+$ ]] || return 1
                    for w in $PRIME_DETECT; do [[ "$w" =~ ^vram:([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -ge "$n" ] && return 0; done
                    return 1 ;;
            *)      [[ " $PRIME_DETECT " == *" $t "* ]] ;;
        esac
        return
    fi
    case "$t" in
        app:?*) detect_app "${t#app:}"; return ;;
        vram:*) n="${t#vram:}"; [[ "$n" =~ ^[0-9]+$ ]] || return 1
                _det_collect; [ "$(_det_gb)" -gt 0 ] && [ "$(_det_gb)" -ge "$n" ]; return ;;
        printer|browser)
                [[ " $_DETECT_SLOW " == *" $t="* ]] || { if "_det_$t"; then _DETECT_SLOW+=" $t=1"; else _DETECT_SLOW+=" $t=0"; fi; }
                [[ " $_DETECT_SLOW " == *" $t=1"* ]]; return ;;
    esac
    _det_collect
    [[ "$_DETECT_FACTS" == *" $t "* ]]
}

# detect_when "<SUGGEST_WHEN>" — every term true; "a|b" inside a term is either
detect_when() {
    local term alt alts ok
    [ -n "${1// /}" ] || return 1
    for term in $1; do
        ok=1; IFS='|' read -r -a alts <<<"$term"
        for alt in "${alts[@]}"; do [ -n "$alt" ] && detect_test "$alt" && { ok=0; break; }; done
        [ $ok = 0 ] || return 1
    done
    return 0
}

detect_list() {
    local w
    if [ -n "${PRIME_DETECT+set}" ]; then for w in $PRIME_DETECT; do echo "$w"; done; return 0; fi
    _det_collect
    for w in $_DETECT_FACTS; do echo "$w"; done
    [ "$(_det_gb)" -lt 1 ] || echo "vram:$(_det_gb)"
    for w in printer browser; do detect_test "$w" && echo "$w"; done
    return 0
}
# graphics memory in whole GB as cards are sold: GiB, allowing 256 MiB the card keeps
# for itself (a 16 GB card reports 15.9; a 512 MB share of system memory is 0)
_det_gb() { echo $(( (_DETECT_VRAM + 268435456) / 1073741824 )); }

detect_summary() {   # detect_summary ["<detect_list output>"]
    local t out=() g=() gb
    t=" $(if [ $# -gt 0 ]; then printf '%s' "$1"; else detect_list; fi | paste -sd' ') "
    if [[ "$t" == *" vm "* ]]; then out+=("Virtual machine")
    elif [[ "$t" == *" laptop "* ]]; then out+=("Laptop")
    else out+=("Desktop"); fi
    [[ "$t" == *" gpu:amd "* ]] && g+=(AMD)
    [[ "$t" == *" gpu:intel "* ]] && g+=(Intel)
    [[ "$t" == *" gpu:nvidia "* ]] && g+=(NVIDIA)
    if [ ${#g[@]} -gt 0 ]; then
        gb="$(sed -n 's/.* vram:\([0-9]*\) .*/\1/p' <<<"$t")"
        if [ ${#g[@]} -gt 1 ]; then out+=("${g[0]} and ${g[1]}${g[2]:+ and ${g[2]}} graphics")
        elif [[ "$t" == *" gpu:discrete "* ]]; then out+=("${g[0]} graphics card${gb:+ ($gb GB)}")
        else out+=("${g[0]} graphics"); fi
    fi
    [[ "$t" == *" bluetooth "* ]] && out+=(Bluetooth)
    [[ "$t" == *" camera "* ]] && out+=(camera)
    [[ "$t" == *" printer "* ]] && out+=(printer)
    [[ "$t" == *" touchscreen "* ]] && out+=(touchscreen)
    local IFS='|'; printf '%s\n' "${out[*]}" | sed 's/|/ · /g'
}
