"""Preselect Prime on a newly installed login screen, without automatic login."""
import json
from pathlib import Path
import sys


def seed(directory, manager, user):
    if directory.is_symlink():
        raise ValueError("Unexpected login state directory")
    if manager == "regreet":
        # ReGreet indexes sessions by display name, SDDM by absolute path.
        account = json.dumps(user, ensure_ascii=False)
        name = "state.toml"
        data = f'last_user = {account}\n\n[user_to_last_sess]\n{account} = "Prime"\n'
    elif manager == "sddm":
        name = "state.conf"
        data = "[Last]\nSession=/usr/share/wayland-sessions/prime.desktop\n"
    else:
        raise ValueError("Unknown login manager")
    try:
        state = (directory / name).open("x", encoding="utf-8")
    except FileExistsError:
        return
    with state:
        state.write(data)


if __name__ == "__main__":
    seed(Path("/var/lib") / sys.argv[1], sys.argv[1], sys.argv[2])
