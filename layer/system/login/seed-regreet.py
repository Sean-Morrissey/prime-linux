"""Select Prime for the installing account on a new ReGreet installation."""
import json
from pathlib import Path
import sys


def seed(directory, user):
    if directory.is_symlink():
        raise ValueError("Unexpected ReGreet state directory")
    # ReGreet indexes sessions by the desktop entry's Name, not its filename.
    account = json.dumps(user, ensure_ascii=False)
    try:
        state = (directory / "state.toml").open("x", encoding="utf-8")
    except FileExistsError:
        return
    with state:
        state.write(f'last_user = {account}\n\n[user_to_last_sess]\n{account} = "Prime"\n')


if __name__ == "__main__":
    seed(Path("/var/lib/regreet"), sys.argv[1])
