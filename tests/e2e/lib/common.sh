# shellcheck shell=bash
# tests/e2e/lib/common.sh — shared by the desktop test layers (sourced, not run).
#
# e2e_results_dir LAYER   where this run's evidence goes, created and printed.
#   $PRIME_TEST_RESULTS (run-all.sh sets it so the layers share one run folder),
#   else ${XDG_STATE_HOME:-~/.local/state}/prime/test-results/<timestamp>; the
#   layer gets its own subfolder. Never inside the Git checkout the tests run
#   from: that checkout may be the installed desktop, and the suite's own
#   clean-tree contract would fail on its own output.
#
# optional_state NAME     absent | disabled | enabled, for an optional component
#   (one the person can leave out or switch off, such as the Whiteboard add-on).
# optional_check NAME     prints "PASS|FAIL|SKIP<TAB>detail" lines for the state:
#   enabled  → its service must be active
#   disabled → its service must be inactive, and no shortcut or menu entry may
#              still point at it
#   absent   → one SKIP line saying so
#   Never starts, enables or changes anything.
#
# Stand-ins for fixtures: E2E_SYSTEMCTL (default "systemctl --user"),
# E2E_BIND_FILES / E2E_MENU_FILES (newline-separated; defaults below).

_e2e_root() { git -C "$1" rev-parse --show-toplevel 2>/dev/null; }

e2e_results_dir() {
  local layer="$1" run here top dir
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  if [ -n "${PRIME_TEST_RESULTS:-}" ]; then run="$PRIME_TEST_RESULTS"
  else run="${XDG_STATE_HOME:-$HOME/.local/state}/prime/test-results/$(date +%Y%m%d-%H%M%S)"; fi
  dir="$(realpath -m "$run/$layer")"
  top="$(_e2e_root "$here")"
  if [ -n "$top" ]; then
    top="$(realpath -m "$top")"
    case "$dir/" in "$top"/*)
      echo "refusing to write test results inside the checkout ($top): set PRIME_TEST_RESULTS to a folder outside it" >&2
      return 2 ;;
    esac
  fi
  mkdir -p "$dir" || return 2
  printf '%s\n' "$dir"
}

# ── optional components ──────────────────────────────────────────────────────
# optional_spec NAME → sets OPT_UNIT, OPT_FILES (paths whose presence means it is
# installed here), OPT_CMD (its command, same meaning), OPT_BIND_RE (a shortcut's
# command) and OPT_MENU_RE (a menu entry)
optional_spec() {
  case "$1" in
    whiteboard)
      OPT_UNIT=prime-whiteboard.service
      OPT_FILES=("$HOME/.config/systemd/user/prime-whiteboard.service" "$HOME/College/whiteboard")
      OPT_CMD=prime-board
      OPT_BIND_RE='prime-board|whiteboard'
      OPT_MENU_RE='"prime\.board"|prime-board|[Ww]hiteboard' ;;
    *) return 1 ;;
  esac
}

_opt_systemctl() { ${E2E_SYSTEMCTL:-systemctl --user} "$@" 2>/dev/null; }

optional_state() {
  local f st installed=0
  optional_spec "$1" || { echo absent; return 1; }
  for f in "${OPT_FILES[@]}"; do [ -e "$f" ] && installed=1; done
  command -v "$OPT_CMD" >/dev/null 2>&1 && installed=1
  st="$(_opt_systemctl is-enabled "$OPT_UNIT")"
  case "$st" in
    enabled|enabled-runtime|static|indirect|alias) echo enabled ;;
    # linked: the unit file is only made available (a personal add-on's unit linked
    # into the user folder) and nothing starts it, so it is switched off
    disabled|masked|masked-runtime|linked|linked-runtime) echo disabled ;;
    *) if [ $installed = 1 ]; then echo disabled; else echo absent; fi ;;
  esac
}

# what still points at it: one "file: line" per shortcut or menu entry
optional_entry_points() {
  local f
  optional_spec "$1" || return 0
  local binds menus
  binds="${E2E_BIND_FILES:-$(printf '%s\n' "$HOME"/.config/hypr/*.conf "$HOME"/.config/hypr/*/*.conf "$HOME"/.config/prime/addons.d/*/hypr.conf "$HOME"/.config/prime/addons.d/*/*.lua "$HOME"/.config/hypr/*.lua)}"
  menus="${E2E_MENU_FILES:-$(printf '%s\n' "$HOME/.config/prime/menu.json" "$HOME"/.config/prime/addons.d/*/menu.json)}"
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    grep -nE '^[[:space:]]*(bind[a-z]*[[:space:]]*=|hl\.bind)' "$f" | grep -E "$OPT_BIND_RE" | sed "s|^|$f:|"
  done <<<"$binds"
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    # "_comment" and other "_…" keys are notes for people, not entries
    grep -nE "$OPT_MENU_RE" "$f" | grep -vE '^[0-9]+:[[:space:]]*"_[A-Za-z_]*"[[:space:]]*:' | sed "s|^|$f:|"
  done <<<"$menus"
}

optional_check() {
  local name="$1" state act entries
  state="$(optional_state "$name")"
  optional_spec "$name" || { printf 'FAIL\t%s is not a known optional component\n' "$name"; return; }
  act="$(_opt_systemctl is-active "$OPT_UNIT")"
  case "$state" in
    enabled)
      if [ "$act" = active ]; then printf 'PASS\t%s is enabled and %s is active\n' "$name" "$OPT_UNIT"
      else printf 'FAIL\t%s is enabled but %s is %s\n' "$name" "$OPT_UNIT" "${act:-not running}"; fi ;;
    disabled)
      if [ "$act" = active ]; then printf 'FAIL\t%s is switched off but %s is still running\n' "$name" "$OPT_UNIT"
      else printf 'PASS\t%s is switched off and %s is not running\n' "$name" "$OPT_UNIT"; fi
      entries="$(optional_entry_points "$name")"
      if [ -n "$entries" ]; then printf 'FAIL\t%s is switched off but a shortcut or menu entry still opens it: %s\n' "$name" "$(printf '%s' "$entries" | head -3 | tr '\n' ';')"
      else printf 'PASS\t%s is switched off and no shortcut or menu entry points at it\n' "$name"; fi ;;
    *) printf 'SKIP\t%s is not installed here (optional; nothing to check)\n' "$name" ;;
  esac
}
