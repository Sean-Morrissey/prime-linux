#!/usr/bin/env bash
# Run the timetable, backup, night light and quiet hours timers only where they're used.
# They used to start with every session. Now each is switched on only while its feature
# is in use; this does that once for an existing install. No user service manager (an
# installer in a container): nothing to do. Safe to run twice: it only matches state.
set -eu
t="${PRIME_LAYER:?}/bin/prime-timers"
[ -x "$t" ] || exit 0
systemctl --user show-environment >/dev/null 2>&1 || exit 0
"$t" sync || echo "Some background timers will be set up at the next login." >&2
exit 0
