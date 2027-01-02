"""Profile browser for Prime Settings. All writes go through the settings helper."""
import os
from pathlib import Path
import subprocess
import threading
import time

from gi.repository import Adw, GdkPixbuf, GLib, Gtk

import prime_profiles as profiles

TOOL = str(profiles.LAYER / "bin/prime-settings")


def preview(win, value, *, layout=False):
    """The helper owns the timeout. Exiting Settings closes its input and rolls back."""
    if os.environ.get("PRIME_SETTINGS_DRY") or getattr(win, "profile_busy", False):
        return
    win.profile_busy = True
    win.toast("Preparing the preview…")
    dialog = None

    def ask(proc, end):
        nonlocal dialog
        if proc.poll() is not None or not win.get_visible():
            proc.stdin.close()
            return False
        d = dialog = Adw.AlertDialog(heading="Keep this desktop?")
        d.add_response("cancel", "Revert")
        d.add_response("keep", "Keep changes")
        d.set_response_appearance("keep", Adw.ResponseAppearance.SUGGESTED)
        d.set_close_response("cancel")
        d.set_default_response("cancel")

        def reply(_, response):
            nonlocal dialog
            dialog = None
            if not proc.stdin.closed:
                try:
                    proc.stdin.write(response + "\n")
                    proc.stdin.close()
                except OSError:
                    pass

        def tick():
            if dialog is not d:
                return False
            left = max(0, int(end - time.monotonic() + .99))
            d.set_body(f"Your previous desktop returns automatically in {left} seconds.")
            return left > 0

        d.connect("response", reply)
        tick()
        GLib.timeout_add(500, tick)
        d.present(win)
        return False

    def finish(ok, why):
        win.profile_busy = False
        if dialog:
            dialog.close()
        if win.get_visible():
            win.refresh()
            win.toast(why if not ok else ("Changes kept" if why == "kept" else "Previous desktop restored"))
        return False

    def worker():
        try:
            cmd = [TOOL, "profile", "preview-layout" if layout else "preview", value]
            with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  text=True, start_new_session=True) as proc:
                if proc.stdout.readline().strip() == "preview":
                    GLib.idle_add(ask, proc, time.monotonic() + profiles.SECONDS)
                result = proc.stdout.read().strip()
                error = proc.stderr.read().strip()
                GLib.idle_add(finish, proc.wait() == 0, (error or result or "Couldn't start the preview")[:240])
        except OSError as exc:
            GLib.idle_add(finish, False, str(exc))
    threading.Thread(target=worker, daemon=True).start()


def browse(win, act, quietly, pick_file, confirm):
    dialog = Adw.Dialog(title="Desktop profiles", content_width=680, content_height=610)
    overlay = Adw.ToastOverlay()
    view = Adw.ToolbarView()
    head = Adw.HeaderBar()
    view.add_top_bar(head)
    overlay.set_child(view)
    dialog.set_child(overlay)

    def toast(message):
        overlay.add_toast(Adw.Toast(title=GLib.markup_escape_text(message[:180])))

    def run(message, *args):
        def done(ok, why):
            if ok:
                populate()
            toast(message if ok else why or "Couldn't update the profiles")
        quietly(win, lambda: act(TOOL, "profile", *args), done)

    def inspect(path):
        try:
            item = profiles.load(Path(path))
        except (OSError, ValueError) as exc:
            toast(str(exc))
            return
        d = Adw.AlertDialog(heading="Add " + item["name"] + "?",
                            body=summary(item) + "\n\nYour desktop stays as it is until you choose Preview.")
        d.add_response("cancel", "Cancel")
        d.add_response("add", "Add to profiles")
        d.set_response_appearance("add", Adw.ResponseAppearance.SUGGESTED)
        d.set_close_response("cancel")
        d.connect("response", lambda _, response: run("Theme added", "import", path) if response == "add" else None)
        d.present(win)

    def export(name):
        fd = Gtk.FileDialog(title="Export theme", initial_name=name + ".prime-theme.json")

        def got(d, res):
            try:
                file = d.save_finish(res)
            except GLib.Error:
                return
            if file and file.get_path():
                run("Theme exported", "export", name, file.get_path())
        fd.save(win, None, got)

    def summary(item):
        mode = item["mode"].replace("-", " ").capitalize()
        colour = "Adaptive" if item["adaptive"] else "#" + item["accent"].upper()
        return f"{mode} · {colour} · {item['density'].capitalize()}\n{profiles.LAYOUTS[item['layout']]}"

    def populate():
        page = Adw.PreferencesPage()
        entries = list(profiles.profiles())
        for built_in, heading in ((False, "My profiles"), (True, "Included with Prime")):
            group = Adw.PreferencesGroup(title=heading)
            page.add(group)
            rows = [i for i in entries if i["built_in"] == built_in]
            if not rows:
                group.set_description("Save your current desktop or import a shared theme to see it here.")
            for item in rows:
                name = item["name"]
                row = Adw.ActionRow(title=name, subtitle=summary(item))
                wall = profiles.WALLS / item["wallpaper"]
                if not Path(item["wallpaper"]).is_absolute():
                    try:
                        image = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(wall), 102, 64, True)
                        pic = Gtk.Picture.new_for_pixbuf(image)
                        pic.set_can_shrink(False)
                        row.add_prefix(pic)
                    except GLib.Error:
                        pass
                trial = Gtk.Button(label="Preview", valign=Gtk.Align.CENTER)
                trial.update_property([Gtk.AccessibleProperty.LABEL], ["Preview " + name])
                trial.connect("clicked", lambda _, n=name: (dialog.close(), preview(win, n)))
                row.add_suffix(trial)
                row.set_activatable_widget(trial)
                share = Gtk.Button(icon_name="document-send-symbolic", valign=Gtk.Align.CENTER,
                                   tooltip_text="Export " + name)
                share.add_css_class("flat")
                share.update_property([Gtk.AccessibleProperty.LABEL], ["Export " + name])
                share.connect("clicked", lambda _, n=name: export(n))
                row.add_suffix(share)
                if not built_in:
                    remove = Gtk.Button(icon_name="user-trash-symbolic", valign=Gtk.Align.CENTER,
                                        tooltip_text="Remove " + name)
                    remove.add_css_class("flat")
                    remove.update_property([Gtk.AccessibleProperty.LABEL], ["Remove " + name])
                    remove.connect("clicked", lambda _, n=name: confirm(
                        win, "Remove " + n + "?", "Your current desktop will stay the same.", "Remove",
                        lambda: run("Profile removed", "remove", n)))
                    row.add_suffix(remove)
                group.add(row)
        view.set_content(page)

    add = Gtk.Button(label="Import…")
    add.connect("clicked", lambda _: pick_file(win, "Import a Prime theme", inspect))
    head.pack_start(add)
    populate()
    dialog.present(win)
    return dialog
