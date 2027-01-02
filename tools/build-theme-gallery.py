#!/usr/bin/env python3
"""Package reviewed JSON themes in one offline gallery. No remote content or scripts."""
import argparse
import base64
from html import escape
import io
import json
from pathlib import Path
import sys
import tempfile

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "layer/lib"))
import prime_profiles as profiles  # noqa: E402
import prime_tokens as tokens  # noqa: E402

PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>Theme gallery · Prime Linux</title>
<style>
*{box-sizing:border-box}body{background:#0c0c10;color:#ececef;font:16px/1.55 Inter,system-ui,sans-serif;margin:0}
main{max-width:1180px;margin:auto;padding:36px clamp(20px,5vw,64px)}
header,footer,.line{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap}
header{font-weight:650;letter-spacing:-.02em}header span{color:#a1a1ae;font-weight:450;font-size:14px}
header b:before{content:"";display:inline-block;background:#60a5fa;width:10px;height:10px;border-radius:50%;margin-right:10px}
h1,h2{line-height:1.1;letter-spacing:-.04em}h1{font-size:clamp(36px,5vw,56px);margin:48px 0 12px}h2{font-size:21px;margin:0}
p,footer{color:#b5b5c3}p{margin:0 0 30px;max-width:720px}strong{color:#ececef}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:20px}
article{background:#17171d;border:1px solid #303039;border-radius:18px;overflow:hidden}
.preview{position:relative;aspect-ratio:2/1;background:var(--bg);padding:0}
img{width:100%;height:100%;object-fit:cover}
.panel{position:absolute;left:16%;top:16%;width:68%;height:68%;background:var(--bg);color:var(--ink);
border-radius:var(--corners);box-shadow:0 7px 22px #0005;display:grid;grid-template-columns:28% 1fr;overflow:hidden}
aside{background:var(--side);padding:14px 9px}i{height:5px;background:currentColor;opacity:.22;display:block;border-radius:6px;margin:8px 0}
aside i:first-child{background:var(--accent);opacity:1}.sample{padding:12px 14px;font-size:12px;font-weight:600}
.sample i{width:80%;margin:5px 0}.sample i+i{width:55%}.sample b{display:block;background:var(--accent);width:46%;border-radius:4px;height:15px;margin-top:10px}
article>div+div{padding:19px}small{color:#b5b5c3;font-size:14px;display:block;margin:6px 0 18px}
.dot{height:17px;width:17px;border-radius:50%;background:var(--accent);border:1px solid #ffffff40}
a{display:inline-block;color:#c8e1ff;text-decoration:none;font-size:14px;font-weight:600;padding:8px 14px;background:#21334d;border-radius:24px}
a:hover,a:focus-visible{background:#acd2ff;color:#10151b}a:focus-visible{outline:3px solid white;outline-offset:3px}
footer{font-size:14px;border-top:1px solid #353540;margin-top:36px;padding-top:22px}
</style></head><body><main><header><b>Prime Linux</b><span>Offline collection · Format 1</span></header>
<h1>Theme gallery</h1>
<p>Download a theme, then open <strong>Settings → Appearance → Desktop profiles → Browse → Import</strong>.
Try it for 20 seconds before deciding whether to keep it.</p>
<section aria-label="Available themes">
"""
END = """</section><footer>Each download contains settings in JSON. Wallpapers come from your Prime installation.
<span>Share a look with the Export button in Desktop profiles.</span></footer></main></body></html>
"""


def card(item, home):
    name = escape(item["name"])
    wall = profiles.WALLS / item["wallpaper"]
    with Image.open(wall, formats=("JPEG",)) as image:
        image.thumbnail((820, 480))
        data = io.BytesIO()
        image.save(data, format="JPEG", quality=82)
    image64 = base64.b64encode(data.getvalue()).decode()
    (home / ".config/prime/theme.conf").write_text(
        f"WALL={str(wall)!r}\nMODE={item['mode']}\nACCENT={item['accent']}\n"
        f"ADAPTIVE={int(item['adaptive'])}\nDENSITY={item['density']}\n")
    t = tokens.load_tokens(home)
    palette = t["palette"]
    theme = base64.b64encode((json.dumps(item, indent=2, ensure_ascii=False) + "\n").encode()).decode()
    style = (f"--accent:#{t['accent']};--ink:{palette['ink_1']};--bg:{palette['surface_1']};"
             f"--side:{palette['surface_3']};--corners:{t['rounding']}px")
    mode = item['mode'].replace('-', ' ').capitalize()
    color = 'Adaptive' if item['adaptive'] else 'Fixed colour'
    layout = profiles.LAYOUTS[item['layout']]
    return f"""<article style="{style}">
<div class="preview" aria-hidden="true"><img alt="" src="data:image/jpeg;base64,{image64}">
<div class="panel"><aside><i></i><i></i><i></i><i></i></aside>
<div class="sample">Appearance<i></i><i></i><b></b></div></div></div>
<div><div class="line"><h2>{name}</h2><span class="dot"></span></div>
<small>{mode} · {item['density'].capitalize()} · {color}<br>{layout}</small>
<a download="{name}.prime-theme.json" href="data:application/json;base64,{theme}" aria-label="Download {name}">Download theme ↓</a></div>
</article>
"""


def build(source):
    names = {p.stem.casefold() for p in profiles.GALLERY.glob("*.json")}
    cards = []
    with tempfile.TemporaryDirectory() as root:
        home = Path(root)
        (home / ".config/prime").mkdir(parents=True)
        for path in sorted(source.glob("*.json")):
            item = profiles.load(path)
            key = item["name"].casefold()
            if key in names:
                raise ValueError("Choose a unique profile name.")
            names.add(key)
            cards.append(card(item, home))
    if not cards:
        raise ValueError("No themes found.")
    return PAGE + "".join(cards) + END


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--source", type=Path, default=ROOT / "examples/themes")
    args = parser.parse_args()
    try:
        result = build(args.source)
        with args.output.open("x", encoding="utf-8") as out:
            out.write(result)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
