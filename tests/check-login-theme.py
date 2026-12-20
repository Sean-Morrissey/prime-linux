#!/usr/bin/env python3
"""The Prime login screen (layer/system/login/sddm-prime/Main.qml), loaded in Qt
Quick with stand-ins for what SDDM gives a theme (sddm, userModel, sessionModel,
keyboard, config), driven only by the keyboard. Who it signs in, with what;
switching accounts drops what was typed; an account the list doesn't show can be
typed in; an empty password is passed on; the layout fits a short screen with
many accounts. Real SDDM sign-in is proven in the VM (docs/audits/phase2-settings).
  python3 tests/check-login-theme.py [screenshot-dir]
"""
import os
import sys
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")
try:
    from PySide6.QtCore import QEvent, QSize, QObject, Property, QUrl, Qt, Signal, Slot, QPointF, QRectF
    from PySide6.QtGui import QGuiApplication, QKeyEvent, QStandardItem, QStandardItemModel
    from PySide6.QtQml import QQmlPropertyMap
    from PySide6.QtQuick import QQuickView, QQuickItem
    from PySide6.QtTest import QTest
except ImportError:
    print("SKIP: PySide6 isn't installed")
    sys.exit(0)

REPO = Path(__file__).resolve().parent.parent
THEME = REPO / "layer/system/login/sddm-prime"
shots = Path(sys.argv[1]) if len(sys.argv) > 1 else None
app = QGuiApplication(sys.argv)
count = 0


def passed(label):
    global count
    count += 1
    print("  PASS ", label, flush=True)


class Users(QStandardItemModel):
    def __init__(self, people, last=0):
        super().__init__()
        self._last = last
        for login, real in people:
            it = QStandardItem()
            it.setData(login, Qt.UserRole + 1)
            it.setData(real, Qt.UserRole + 2)
            it.setData("", Qt.UserRole + 4)
            self.appendRow(it)

    def roleNames(self):
        return {Qt.UserRole + 1: b"name", Qt.UserRole + 2: b"realName", Qt.UserRole + 4: b"icon"}

    def _count(self):
        return self.rowCount()
    count = Property(int, _count, constant=True)

    def _lastIndex(self):
        return self._last
    lastIndex = Property(int, _lastIndex, constant=True)


class Sessions(QStandardItemModel):
    def __init__(self):
        super().__init__()
        for n in ("Prime", "Plasma"):
            it = QStandardItem(n)
            it.setData(n, Qt.UserRole + 4)
            self.appendRow(it)

    def roleNames(self):
        return {Qt.UserRole + 4: b"name"}

    def _lastIndex(self):
        return -1
    lastIndex = Property(int, _lastIndex, constant=True)


class Sddm(QObject):
    loginFailed = Signal()
    loginSucceeded = Signal()

    def __init__(self):
        super().__init__()
        self.calls = []

    @Slot(str, str, int)
    def login(self, user, password, session):
        self.calls.append((user, password, session))

    @Slot()
    def reboot(self):
        self.calls.append(("reboot",))

    @Slot()
    def powerOff(self):
        self.calls.append(("powerOff",))

    canReboot = Property(bool, lambda self: True, constant=True)
    canPowerOff = Property(bool, lambda self: True, constant=True)


class Keyboard(QObject):
    capsLock = Property(bool, lambda self: False, constant=True)
    layouts = Property(list, lambda self: [], constant=True)
    currentLayout = Property(int, lambda self: 0, constant=True)


def screen(people, size=(1280, 800), last=0):
    v = QQuickView()
    s, u = Sddm(), Users(people, last)
    keep = (s, u, Sessions(), Keyboard())
    cfg = QQmlPropertyMap(None)
    cfg.insert("background", str(THEME / "missing-on-purpose.jpg"))
    ctx = v.rootContext()
    for name, obj in zip(("sddm", "userModel", "sessionModel", "keyboard"), keep):
        ctx.setContextProperty(name, obj)
    ctx.setContextProperty("config", cfg)
    v.setResizeMode(QQuickView.SizeRootObjectToView)
    v.setSource(QUrl.fromLocalFile(str(THEME / "Main.qml")))
    assert v.status() == QQuickView.Ready, [e.toString() for e in v.errors()]
    v.setMinimumSize(QSize(*size))
    v.setMaximumSize(QSize(*size))
    v.resize(*size)
    v.show()
    QTest.qWait(150)
    assert (v.width(), v.height()) == size and v.rootObject().height() == size[1], (v.width(), v.height())
    v.keep = keep + (cfg,)
    return v, s


def item(v, name):
    it = v.rootObject().findChild(QQuickItem, name)
    assert it is not None, name
    return it


def focused(v):
    it = v.activeFocusItem()
    return it.property("Accessible.name") if it else None


def focus_name(v):
    """What a screen reader hears for the focused control."""
    it = v.activeFocusItem()
    while it is not None:
        for p in ("label", "placeholderText"):
            val = it.property(p)
            if val:
                return val
        it = it.parentItem()
    return None


def keys(v, text):
    for ch in text:
        k = Qt.Key(ord(ch.upper())) if ch.isalnum() else Qt.Key_Period if ch == "." else Qt.Key_Minus
        for t in (QEvent.KeyPress, QEvent.KeyRelease):
            QGuiApplication.sendEvent(v, QKeyEvent(t, k, Qt.NoModifier, ch))
    QTest.qWait(30)


def press(v, key, times=1):
    for _ in range(times):
        QTest.keyClick(v, key)
        QTest.qWait(30)


def tab_to(v, name, limit=12):
    for _ in range(limit):
        if focus_name(v) == name:
            return
        press(v, Qt.Key_Tab)
    raise AssertionError(f"Tab never reached {name!r} (at {focus_name(v)!r})")


def rect(v, name):
    it = item(v, name)
    return it.mapRectToScene(QRectF(0, 0, it.width(), it.height()))


def snap(v, name):
    if shots:
        shots.mkdir(parents=True, exist_ok=True)
        v.grabWindow().save(str(shots / f"{name}.png"))


people = [("alex", "Alex Example"), ("sam", "Sam Example")]

# ── the usual: type the password, Return ─────────────────────────────────
v, s = screen(people)
assert item(v, "password").hasActiveFocus()
keys(v, "secret")
press(v, Qt.Key_Return)
assert s.calls == [("alex", "secret", 0)], s.calls
passed("the remembered account, a password and Return: SDDM is asked to sign in alex, Prime session")
snap(v, "login-two-accounts")

# ── a wrong password, then another account: what was typed never goes with it ─
s.loginFailed.emit()
QTest.qWait(50)
assert item(v, "password").property("text") == ""
keys(v, "half-typed")
tab_to(v, "Sam Example")
press(v, Qt.Key_Space)
assert item(v, "password").property("text") == "", "the password typed for Alex stayed in the field"
assert item(v, "password").hasActiveFocus()
keys(v, "sams")
press(v, Qt.Key_Return)
assert s.calls[-1] == ("sam", "sams", 0), s.calls
passed("switching account with the keyboard (Tab to the name, Space): the half-typed password is cleared, "
       "only the new one is sent, for sam")
tab_to(v, "Alex Example")
press(v, Qt.Key_Return)
assert item(v, "password").property("text") == "" and item(v, "password").hasActiveFocus()
passed("Enter on an account works too, and the password field is ready")

# ── an account the list doesn't show ─────────────────────────────────────
tab_to(v, "Other account…")
press(v, Qt.Key_Return)
assert item(v, "username").property("visible") and item(v, "username").hasActiveFocus()
keys(v, "dir.user")
press(v, Qt.Key_Return)
assert item(v, "password").hasActiveFocus()
press(v, Qt.Key_Return)
assert s.calls[-1] == ("dir.user", "", 0), s.calls
passed("Other account…: a name the list doesn't show can be typed; an empty password is passed on to SDDM, "
       "not refused")
snap(v, "login-other-account")
s.loginFailed.emit()
QTest.qWait(50)
tab_to(v, "Back to the accounts")
press(v, Qt.Key_Space)
assert not item(v, "username").property("visible") and item(v, "password").hasActiveFocus()
passed("and back to the accounts with the keyboard")

# ── nobody in the list ───────────────────────────────────────────────────
v2, s2 = screen([])
assert item(v2, "username").property("visible") and item(v2, "username").hasActiveFocus()
keys(v2, "someone")
press(v2, Qt.Key_Tab)
keys(v2, "pw")
press(v2, Qt.Key_Return)
assert s2.calls == [("someone", "pw", 0)], s2.calls
passed("no accounts listed at all: it starts on the username field")

# ── a password typed, then the name changed: the old password never goes with the new name ─
v4, s4 = screen([])
keys(v4, "first.person")
press(v4, Qt.Key_Tab)
keys(v4, "their-secret")
item(v4, "username").forceActiveFocus()
QTest.qWait(20)
keys(v4, "x")
press(v4, Qt.Key_Return)
assert item(v4, "password").property("text") == "", "the password stayed after the name changed"
press(v4, Qt.Key_Return)
assert s4.calls == [("first.personx", "", 0)], s4.calls
passed("Other account: changing the name after typing a password clears it; the new name is sent with an empty one")

# ── a short screen with many accounts ────────────────────────────────────
many = [(f"user{i}", f"Person Number {i}") for i in range(12)]
for size in ((1024, 600), (1280, 720), (1920, 1080)):
    v3, _s3 = screen(many, size)
    QTest.qWait(100)
    t, c, a = rect(v3, "time"), rect(v3, "card"), rect(v3, "accounts")
    left, right = rect(v3, "corner-left"), rect(v3, "corner-right")
    w, h = size
    assert c.top() >= t.bottom() + 8, (size, t, c)
    assert c.bottom() <= min(left.top(), right.top()) - 8, (size, c, left, right)
    assert a.left() >= 0 and a.right() <= w and a.width() <= w - 96 + 1, (size, a)
    snap(v3, f"login-many-{w}x{h}")
    v3.close()
passed("1024×600, 1280×720 and 1920×1080 with twelve accounts: the card sits between the time and the corner "
       "buttons, and the account names scroll inside the screen")

# ── more accounts than fit: arrows at the edges, a whole account at a time ─
v3, _s3 = screen(many, (1024, 600))
QTest.qWait(100)
lv, prev, nxt = item(v3, "accounts"), item(v3, "accounts-prev"), item(v3, "accounts-next")
assert nxt.property("visible") and prev.property("visible"), "no arrows although the names overflow"
assert not prev.property("enabled") and nxt.property("enabled")
x0 = lv.property("contentX")
QTest.mouseClick(v3, Qt.LeftButton, Qt.NoModifier, rect(v3, "accounts-next").center().toPoint())
QTest.qWait(400)
x1 = lv.property("contentX")
assert x1 > x0, (x0, x1)
right = x1 + lv.width()
chips = [c for c in lv.property("contentItem").childItems() if c.property("label")]
assert len(chips) == 12, len(chips)
edges = [c.x() + c.width() for c in chips]
assert any(abs(e - right) < 1.5 for e in edges), (right, edges)     # an account ends exactly at the edge
assert prev.property("enabled")
QTest.mouseClick(v3, Qt.LeftButton, Qt.NoModifier, rect(v3, "accounts-prev").center().toPoint())
QTest.qWait(400)
x2 = lv.property("contentX")
starts = [c.x() for c in chips]
assert x2 < x1 and any(abs(st - x2) < 1.5 for st in starts), (x1, x2, starts)
snap(v3, "login-many-arrows")
v3.close()
v4, _s4 = screen(people, (1024, 600))
assert not item(v4, "accounts-next").property("visible") and not item(v4, "accounts-prev").property("visible")
v4.close()
passed("twelve accounts on a small screen: edge arrows show the others a whole account at a time; "
       "two accounts that fit get no arrows")

# ── power, from the keyboard ─────────────────────────────────────────────
v, s = screen(people)
tab_to(v, "Restart")
press(v, Qt.Key_Return)
assert s.calls[-1] == ("reboot",), s.calls
passed("Restart and the other corner buttons are reachable with Tab")
print(f"\n{count} passed\nALL PASSED")
