#!/usr/bin/env python3
"""Working inventory of every control the Settings app builds.

Reads layer/bin/prime-system-settings without running it and prints one
tab-separated row per control: page, title, kind, action, readback source,
condition, exact search target, whether any test names it, source line and
a first-pass gap note. Titles are code strings only; no live device, network
or user data is read.

    python3 tools/settings-inventory.py > docs/audits/phase2-settings/controls.tsv
"""
import ast, sys, re, pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent
src_path = ROOT / 'layer/bin/prime-system-settings'
tests_dir = ROOT / 'tests'
src = pathlib.Path(src_path).read_text()
tree = ast.parse(src)
HELPERS = {"info":1,"opener":1,"goto":2,"buttons_row":1,"switch":2,"switch_row":2,"choice":2,
           "slider":2,"usage_bar":1,"pack_group":2,"reset_section_group":3,"missing":1,"form_dialog":1,"key_dialog":1,"pick_file":1}
tests_text = "\n".join(p.read_text(errors="ignore") for p in pathlib.Path(tests_dir).rglob("*") if p.is_file() and p.suffix in (".sh",".py",""))
# ROW_TARGETS
rt = {}
for n in tree.body:
    if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "ROW_TARGETS":
        rt = ast.literal_eval(n.value)
def text(node):
    if isinstance(node, ast.Constant) and isinstance(node.value, str): return node.value
    if isinstance(node, ast.JoinedStr):
        return "".join(v.value if isinstance(v, ast.Constant) else "{…}" for v in node.values)
    return "‹" + ast.unparse(node)[:40] + "›"
def action(name, call):
    a = call.args
    try:
        if name == "opener": return "opens " + " ".join(text(x) for x in a[3].elts) if isinstance(a[3], ast.List) else ast.unparse(a[3])[:60]
        if name == "goto": return "goes to page " + text(a[4])
        if name in ("switch","switch_row","choice","slider"):
            last = a[-1] if name!="slider" else a[8]
            s = ast.unparse(last)
            cmds = re.findall(r"""(?:ok|act|sh|run|spawn|Popen)\(\s*['"]([\w./-]+)['"](?:,\s*['"]([\w-]+)['"])?""", s)
            if cmds: return "; ".join(" ".join(c).strip() for c in dict.fromkeys(cmds))
            calls = re.findall(r"\b([a-z_]{3,})\(", s)
            return "calls " + ",".join(list(dict.fromkeys(c for c in calls if c not in ("lambda","done","str","int","float")))[:3]) if calls else s[:50]
        if name == "buttons_row":
            if isinstance(a[2], ast.List):
                return " / ".join(text(e.elts[0]) for e in a[2].elts if isinstance(e, ast.Tuple)) + " buttons"
            return "buttons " + ast.unparse(a[2])[:40]
        if name == "info": return "read-only"
        if name == "usage_bar": return "read-only bar"
        if name == "form_dialog": return "dialog"
    except Exception as e: return "?"
    return name
rows = []
class V(ast.NodeVisitor):
    def __init__(s, page): s.page, s.cond = page, []
    def visit_If(s, n):
        s.cond.append(ast.unparse(n.test)[:45]); 
        for c in n.body: s.visit(c)
        s.cond.pop()
        if n.orelse:
            s.cond.append("not " + ast.unparse(n.test)[:41])
            for c in n.orelse: s.visit(c)
            s.cond.pop()
    def visit_For(s, n):
        s.cond.append("per item: " + ast.unparse(n.target)[:20]); s.generic_visit(n); s.cond.pop()
    def visit_Call(s, n):
        f = n.func.id if isinstance(n.func, ast.Name) else None
        if f in HELPERS and len(n.args) > HELPERS[f]:
            title = text(n.args[HELPERS[f]])
            if f in ("form_dialog","key_dialog","pick_file"): kind = "dialog"
            else: kind = f
            ri = {"switch":4,"switch_row":4,"choice":5,"slider":7}.get(f)
            rb = ast.unparse(n.args[ri])[:60] if ri is not None and len(n.args) > ri else ("live read on build" if f in ("info","usage_bar") else "")
            rows.append(dict(page=s.page, title=title, kind=kind, action=action(f, n), readback=rb,
                             cond=" & ".join(s.cond), line=n.lineno))
        elif isinstance(n.func, ast.Attribute) and isinstance(n.func.value, ast.Name) and n.func.value.id=="Adw" \
                and n.func.attr in ("ActionRow","SwitchRow","ComboRow","SpinRow","EntryRow","ExpanderRow"):
            kw={k.arg:k.value for k in n.keywords}
            if "title" in kw:
                rows.append(dict(page=s.page, title=text(kw["title"]), kind="custom "+n.func.attr, action="custom handler", readback="see source",
                                 cond=" & ".join(s.cond), line=n.lineno))
        s.generic_visit(n)
for fn in ast.walk(tree):
    if isinstance(fn, ast.FunctionDef) and (fn.name.startswith("p_") or fn.name in ("appearance_studio","password_dialog","keep_or_revert")):
        page = {"appearance_studio":"appearance","password_dialog":"accounts","keep_or_revert":"display"}.get(fn.name, fn.name[2:])
        v = V(page)
        for c in fn.body: v.visit(c)
seen=set(); out=[]
for r in sorted(rows, key=lambda r:(r["page"], r["line"])):
    k=(r["page"],r["title"],r["line"])
    if k in seen: continue
    seen.add(k)
    r["search"] = "exact" if r["title"] in rt.get(r["page"], {}) else ""
    t = r["title"]
    r["tested"] = "yes" if ("{…}" not in t and "‹" not in t and len(t) > 3 and t in tests_text) else ""
    out.append(r)
ROFI = {"prime-wifi", "prime-bluetooth", "prime-keyboard", "prime-default-apps", "prime-addon",
        "prime-file-history", "prime-webapp", "prime-desktop-backup", "prime-emoji", "prime-clip-picker"}
EXTERNAL = {"blueman-manager", "nwg-displays", "pavucontrol", "nm-connection-editor", "system-config-printer",
            "gnome-software", "gnome-text-editor", "swaync-client"}
for r in out:
    gaps = []
    tool = r["action"].split()[1] if r["action"].startswith("opens ") and len(r["action"].split()) > 1 else ""
    if tool in ROFI: gaps.append("opens a Rofi picker")
    if tool in EXTERNAL: gaps.append("opens an external app")
    if r["kind"] not in ("info", "usage_bar", "missing", "dialog") and not r["search"] and "‹" not in r["title"] and "{…}" not in r["title"]:
        gaps.append("no exact search target")
    if r["kind"] not in ("info", "usage_bar") and not r["tested"]: gaps.append("no test names it")
    r["gap"] = "; ".join(gaps)
cols = ("page", "title", "kind", "action", "readback", "cond", "search", "tested", "line", "gap")
print("\t".join(cols))
for r in out:
    print("\t".join(str(r.get(c, "")).replace("\t", " ").replace("\n", " ") for c in cols))
