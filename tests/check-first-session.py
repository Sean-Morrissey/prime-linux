"""Check initial settings alongside another desktop's GTK profile."""
from pathlib import Path
import sys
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
