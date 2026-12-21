#!/usr/bin/env bash
# Remove the old reverse-engineering and gaming-check command links
#
# prime-rea is gone, and prime-gaming-check moved into the Gaming pack (its menu
# opens it from there). Their ~/.local/bin links would point at nothing. Each is
# removed only if it is a link into Prime's layer; anything else with that name is
# someone's own and stays. Safe to run twice.
LAYER="${PRIME_LAYER:?}"
HOME_LAYER="${PRIME_HOME:-$HOME/.local/share/prime-linux}/layer"
for c in prime-rea prime-gaming-check; do
    l="$HOME/.local/bin/$c"
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in
        "$LAYER"/*|"$HOME_LAYER"/*) rm -f "$l" ;;
    esac
done
exit 0
