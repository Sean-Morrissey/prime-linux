// Prime Linux login screen (SDDM, Qt 6). The same look as the lock screen and
// Welcome: the Tide wallpaper under a dark veil, the time, one account card and a
// rounded password field. Session, keyboard layout and power sit quietly in the
// corners. Only SDDM's own objects (sddm, userModel, sessionModel, keyboard) are used.
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Rectangle {
    id: root
    width: 1280; height: 800
    color: "#0a0a0e"

    readonly property color accent: config.accent || "#60a5fa"
    readonly property color ink1: "#ececef"
    readonly property color ink2: "#b0b3bd"
    readonly property color ink3: "#8c8e99"
    readonly property color glass: Qt.rgba(0.08, 0.08, 0.10, 0.62)
    readonly property string font: "Inter"
    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: {
        // Prime first when nothing was chosen before
        for (var i = 0; i < sessionModel.rowCount(); i++)
            if (sessionModel.data(sessionModel.index(i, 0), Qt.UserRole + 4) === "Prime") return sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : i
        return Math.max(0, sessionModel.lastIndex)
    }
    property string failed: ""
    // an account the list doesn't show (or no list at all): typed in by name
    property bool manual: userModel.count === 0

    function userRole(role) {
        var names = { name: Qt.UserRole + 1, realName: Qt.UserRole + 2, icon: Qt.UserRole + 4 }
        return userModel.data(userModel.index(userIndex, 0), names[role]) || ""
    }
    function accountName(i) {
        var m = userModel.index(i, 0)
        return userModel.data(m, Qt.UserRole + 2) || userModel.data(m, Qt.UserRole + 1) || ""
    }
    function sessionName(i) { return sessionModel.data(sessionModel.index(i, 0), Qt.UserRole + 4) || "" }
    function shownName() { return manual ? "" : (userRole("realName") || userRole("name")) }
    function loginName() { return manual ? username.text.trim() : userRole("name") }
    // a different account: what was typed for the last one goes, never sent for this one
    function selectUser(i) {
        manual = false; userIndex = i; password.text = ""; failed = ""
        password.forceActiveFocus()
    }
    function otherAccount() {
        manual = true; username.text = ""; password.text = ""; failed = ""
        username.forceActiveFocus()
    }
    // the next whole account past an edge comes fully into view at that edge
    function pageAccounts(dir) {
        var edge = dir > 0 ? accounts.contentX + accounts.width - 1 : accounts.contentX + 1
        var i = accounts.indexAt(edge, 15)
        if (i < 0) return
        var it = accounts.itemAtIndex(i)
        var whole = dir > 0 ? it.x + it.width <= accounts.contentX + accounts.width + 0.5
                            : it.x >= accounts.contentX - 0.5
        if (whole) i += dir
        i = Math.max(0, Math.min(accounts.count - 1, i))
        it = accounts.itemAtIndex(i)
        var to = dir > 0 ? it.x + it.width - accounts.width : it.x
        accounts.contentX = Math.max(0, Math.min(accounts.contentWidth - accounts.width, to))
    }
    function login() {
        if (!loginName().length) { username.forceActiveFocus(); return }
        root.failed = ""
        // an empty password is passed on too: some accounts sign in without one
        sddm.login(loginName(), password.text, root.sessionIndex)
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.failed = root.manual ? "That name or password didn't work. Try again." : "That password didn't work. Try again."
            password.text = ""; password.forceActiveFocus(); shake.start()
        }
        function onLoginSucceeded() { root.failed = "" }
    }

    Image {
        anchors.fill: parent
        source: config.background || "background.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle {           // the veil: darker at the top and bottom, so text reads on any wallpaper
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.04, 0.04, 0.06, 0.70) }
            GradientStop { position: 0.45; color: Qt.rgba(0.04, 0.04, 0.06, 0.35) }
            GradientStop { position: 1.0; color: Qt.rgba(0.04, 0.04, 0.06, 0.78) }
        }
    }

    // ── the time ────────────────────────────────────────────────────────────
    Column {
        id: time
        objectName: "time"
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * (parent.height < 700 ? 0.06 : 0.12)
        spacing: 2
        Text {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: Math.round(root.height * (root.height < 700 ? 0.085 : 0.11)); font.weight: Font.DemiBold
            color: root.ink1
            text: Qt.formatTime(new Date(), Qt.locale().timeFormat(Locale.ShortFormat).replace(/:ss/, ""))
        }
        Text {
            id: date
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: Math.max(14, Math.round(root.height * 0.024))
            color: root.ink2
            text: Qt.formatDate(new Date(), "dddd d MMMM")
        }
        Timer {
            interval: 1000; running: true; repeat: true
            onTriggered: {
                clock.text = Qt.formatTime(new Date(), Qt.locale().timeFormat(Locale.ShortFormat).replace(/:ss/, ""))
                date.text = Qt.formatDate(new Date(), "dddd d MMMM")
            }
        }
    }

    // ── who, and the password ───────────────────────────────────────────────
    component Chip: Button {      // an account, or "Other account…": reachable with Tab, Enter or Space picks it
        id: chip
        property string label
        property bool current: false
        property bool quiet: false          // a link, not an account
        height: 30
        leftPadding: 14; rightPadding: 14
        font.family: root.font; font.pixelSize: 13
        Accessible.name: label
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        contentItem: Text {
            text: chip.label; font: chip.font; verticalAlignment: Text.AlignVCenter
            color: chip.current ? "#0a0a0e" : (chip.hovered || chip.activeFocus ? root.ink1 : root.ink2)
        }
        background: Rectangle {
            radius: 15
            color: chip.current ? root.accent : chip.hovered ? Qt.rgba(1, 1, 1, 0.14) : chip.quiet ? "transparent" : root.glass
            border.width: chip.activeFocus ? 2 : 0
            border.color: root.accent
        }
    }

    component Edge: Button {      // an arrow beside the account names; Tab still reaches every account itself
        id: edgeBtn
        property string label
        width: 30; height: 30
        activeFocusOnTab: false
        font.family: root.font; font.pixelSize: 18
        opacity: enabled ? 1 : 0.35
        contentItem: Text {
            text: edgeBtn.label; font: edgeBtn.font; color: edgeBtn.hovered ? root.ink1 : root.ink2
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle { radius: 15; color: edgeBtn.hovered ? Qt.rgba(1, 1, 1, 0.14) : root.glass }
    }

    Column {
        id: card
        objectName: "card"
        anchors.horizontalCenter: parent.horizontalCenter
        // under the time, above the corner buttons, on any screen
        y: Math.max(time.y + time.height + 24, Math.min(parent.height * 0.5, parent.height - height - 88))
        spacing: root.height < 700 ? 10 : 14
        SequentialAnimation on x {
            id: shake; running: false
            NumberAnimation { to: card.x - 10; duration: 50 }
            NumberAnimation { to: card.x + 10; duration: 70 }
            NumberAnimation { to: card.x; duration: 50 }
        }

        Item {
            id: avatar
            width: Math.round(Math.max(64, Math.min(96, root.height * 0.1))); height: width
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle {
                id: initials
                anchors.fill: parent; radius: width / 2
                color: root.accent
                Text {
                    anchors.centerIn: parent
                    visible: !root.manual
                    font.family: root.font; font.pixelSize: Math.round(avatar.width * 0.42); font.weight: Font.DemiBold
                    color: "#0a0a0e"
                    text: root.shownName().slice(0, 1).toUpperCase()
                }
                Item {     // someone not in the list: a plain person, drawn
                    anchors.fill: parent
                    visible: root.manual
                    Rectangle { width: parent.width * 0.34; height: width; radius: width / 2; color: "#0a0a0e"; opacity: 0.8
                                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.2 }
                    Rectangle { width: parent.width * 0.56; height: parent.height * 0.26; radius: height / 2; color: "#0a0a0e"; opacity: 0.8
                                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.58 }
                }
            }
            Image {        // the account's own picture, when it has one, in the same circle
                id: face
                anchors.fill: parent
                source: !root.manual && root.userRole("icon") ? "file://" + root.userRole("icon") : ""
                fillMode: Image.PreserveAspectCrop
                visible: false
            }
            Rectangle {
                anchors.fill: parent; radius: width / 2; clip: true; color: "transparent"
                visible: !root.manual && face.status === Image.Ready
                layer.enabled: true
                Image { anchors.fill: parent; source: face.source; fillMode: Image.PreserveAspectCrop }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !root.manual
            font.family: root.font; font.pixelSize: 20; font.weight: Font.Medium
            color: root.ink1
            text: root.shownName()
        }

        component Field: TextField {
            id: field
            width: 260; height: 40
            placeholderTextColor: root.ink3
            color: root.ink1
            font.family: root.font; font.pixelSize: 15
            leftPadding: 16; rightPadding: 16
            background: Rectangle {
                radius: 20
                color: root.glass
                border.width: field.activeFocus ? 2 : 1
                border.color: field.activeFocus ? root.accent : Qt.rgba(1, 1, 1, 0.14)
            }
        }
        Row {             // lined up with the password field, which has the arrow beside it
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            visible: root.manual
            Field {
                id: username
                objectName: "username"
                visible: root.manual
                placeholderText: "Username"
                Accessible.name: "Username"
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                Keys.onReturnPressed: password.forceActiveFocus()
                Keys.onEnterPressed: password.forceActiveFocus()
                // another name is another person: a password typed for the last one never goes with it
                onTextChanged: { root.failed = ""; password.text = "" }
            }
            Item { width: 40; height: 40 }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Field {
                id: password
                objectName: "password"
                echoMode: TextInput.Password
                placeholderText: "Password"
                focus: !root.manual
                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                Accessible.name: root.manual ? "Password" : "Password for " + root.shownName()
            }
            RoundButton {
                id: go
                width: 40; height: 40
                opacity: password.text.length > 0 ? 1 : 0.45
                onClicked: root.login()
                Accessible.name: "Sign in"
                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                background: Rectangle { radius: 20; color: root.accent; border.width: go.activeFocus ? 2 : 0; border.color: root.ink1 }
                contentItem: Text {
                    text: "→"; color: "#0a0a0e"; font.pixelSize: 20; font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: 13
            color: root.failed ? "#f87171" : root.ink3
            text: root.failed || (keyboard.capsLock ? "Caps Lock is on" : " ")
        }
        // the other accounts on this computer, by name; they scroll sideways when there are many,
        // with an arrow at each edge that shows the next whole account
        Row {
            id: accountsRow
            anchors.horizontalCenter: parent.horizontalCenter
            visible: userModel.count > 1
            spacing: 6
            property bool overflow: accounts.contentWidth > root.width - 96
            Edge {
                id: prevAccounts
                objectName: "accounts-prev"
                label: "‹"; Accessible.name: "Earlier accounts"
                visible: accountsRow.overflow
                enabled: !accounts.atXBeginning
                onClicked: root.pageAccounts(-1)
            }
            ListView {
                id: accounts
                objectName: "accounts"
                orientation: ListView.Horizontal
                spacing: 6
                width: Math.min(contentWidth, root.width - 96 - (accountsRow.overflow ? 2 * (30 + 6) : 0)); height: 30
                clip: true
                interactive: contentWidth > width
                keyNavigationEnabled: false
                cacheBuffer: 100000             // every account exists, so Tab reaches the ones scrolled out of sight
                model: userModel
                Behavior on contentX { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                delegate: Chip {
                    label: root.accountName(index)
                    current: !root.manual && index === root.userIndex
                    onClicked: root.selectUser(index)
                    onActiveFocusChanged: if (activeFocus) accounts.positionViewAtIndex(index, ListView.Contain)
                }
            }
            Edge {
                id: nextAccounts
                objectName: "accounts-next"
                label: "›"; Accessible.name: "More accounts"
                visible: accountsRow.overflow
                enabled: !accounts.atXEnd
                onClicked: root.pageAccounts(1)
            }
        }
        Chip {
            id: other
            objectName: "other"
            quiet: true
            anchors.horizontalCenter: parent.horizontalCenter
            visible: userModel.count > 0
            label: root.manual ? "Back to the accounts" : "Other account…"
            onClicked: root.manual ? root.selectUser(root.userIndex) : root.otherAccount()
        }
    }

    // ── the corners: session and keyboard on the left, power on the right ─────
    component Pill: Button {
        id: pill
        property string label
        height: 32
        leftPadding: 14; rightPadding: 14
        font.family: root.font; font.pixelSize: 13
        Accessible.name: label
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        contentItem: Text { text: pill.label; color: pill.hovered || pill.activeFocus ? root.ink1 : root.ink2; font: pill.font; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 16; color: pill.hovered ? Qt.rgba(1, 1, 1, 0.14) : root.glass
                                border.width: pill.activeFocus ? 2 : 0; border.color: root.accent }
    }

    RowLayout {
        objectName: "corner-left"
        anchors { left: parent.left; bottom: parent.bottom; margins: 24 }
        spacing: 8
        Pill {
            label: root.sessionName(root.sessionIndex) || "Session"
            Accessible.name: "Desktop session: " + label
            visible: sessionModel.rowCount() > 1
            onClicked: sessions.open()
            Menu {
                id: sessions
                y: -height - 6
                Repeater {
                    model: sessionModel
                    MenuItem { text: model.name; onTriggered: root.sessionIndex = index }
                }
            }
        }
        Pill {
            visible: keyboard.layouts.length > 1
            label: visible ? keyboard.layouts[keyboard.currentLayout].shortName.toUpperCase() : ""
            Accessible.name: "Keyboard layout"
            onClicked: keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length
        }
    }
    RowLayout {
        objectName: "corner-right"
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        spacing: 8
        Pill { label: "Restart"; visible: sddm.canReboot; onClicked: sddm.reboot() }
        Pill { label: "Shut down"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
    }

    Component.onCompleted: root.manual ? username.forceActiveFocus() : password.forceActiveFocus()
}
