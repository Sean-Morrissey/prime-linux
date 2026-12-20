"""Check initial settings alongside another desktop's GTK profile."""
from pathlib import Path
import runpy
import sys
import tomllib
from tempfile import TemporaryDirectory

layer = Path(__file__).resolve().parents[1] / 'layer'
sys.path.insert(0, str(layer / 'lib'))
from prime_tokens import load_tokens, _render_hyprland_conf


def check(home, expected):
    generated = _render_hyprland_conf(load_tokens(home, layer)).splitlines()
    assert f'$prime_cursor_theme = {expected}' in generated
    print('  PASS  cursor', expected)


with TemporaryDirectory() as tmp:
    home = Path(tmp)
    check(home, 'Breeze_Light')
    for gtk in ('gtk-3.0', 'gtk-4.0'):
        path = home / '.config' / gtk / 'settings.ini'
        path.parent.mkdir(parents=True)
        path.write_text('[Settings]\ngtk-cursor-theme-name=capitaine-cursors\n')
        check(home, 'capitaine-cursors')
    path.write_text('[Settings]\ngtk-cursor-theme-name=Bibata\n')
    check(home, 'Breeze_Light')
    for bad in ('[Settings]\ngtk-cursor-theme-name=X; touch hi\n', 'broken'):
        for path in home.glob('.config/gtk-*/settings.ini'):
            path.write_text(bad)
        check(home, 'Breeze_Light')

seed = (layer / 'seed/kitty/kitty.conf').read_text()
defaults = (layer / 'default/kitty/kitty.conf').read_text()
expanded = seed.replace('include ~/.local/share/prime-linux/layer/default/kitty/kitty.conf', defaults)
assert defaults in expanded and expanded.splitlines().count('include ~/.config/prime/theme/kitty.conf') == 1
print('  PASS  Kitty reads the theme once')

# ReGreet is a fallback for fresh systems without a display manager.

seed_session = runpy.run_path(str(layer / 'system/login/seed-session.py'))['seed']
with TemporaryDirectory() as tmp:
    directory = Path(tmp)
    state = directory / 'state.toml'
    username = 'test.account'
    seed_session(directory, 'regreet', username)
    contents = state.read_text()
    assert tomllib.loads(contents) == {
        'last_user': username, 'user_to_last_sess': {username: 'Prime'}
    }
    assert 'Name=Prime' in (layer / 'system/wayland-sessions/prime.desktop').read_text().splitlines()
    print('  PASS  first login selects the installed Prime session')
    state.write_text('last_user = "other"\n[user_to_last_sess]\nother = "Plasma"\n')
    existing = state.read_bytes()
    seed_session(directory, 'regreet', username)
    assert state.read_bytes() == existing
    print('  PASS  existing session choices survive setup')
    state.unlink()
    state.symlink_to(directory / 'missing')
    seed_session(directory, 'regreet', username)
    assert state.is_symlink() and not state.exists()
    print('  PASS  a dangling state link stays untouched')

with TemporaryDirectory() as tmp:
    directory = Path(tmp)
    state = directory / 'state.conf'
    seed_session(directory, 'sddm', 'test')
    assert state.read_text() == '[Last]\nSession=/usr/share/wayland-sessions/prime.desktop\n'
    print('  PASS  first SDDM login only preselects the Prime session')
    existing = '[Last]\nSession=/usr/share/wayland-sessions/plasma.desktop\n'
    state.write_text(existing)
    seed_session(directory, 'sddm', 'test')
    assert state.read_text() == existing
    print('  PASS  SDDM retains a previous desktop choice')
