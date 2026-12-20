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

    function userRole(role) {
        var names = { name: Qt.UserRole + 1, realName: Qt.UserRole + 2, icon: Qt.UserRole + 4 }
        return userModel.data(userModel.index(userIndex, 0), names[role]) || ""
    }
    function sessionName(i) { return sessionModel.data(sessionModel.index(i, 0), Qt.UserRole + 4) || "" }

    Connections {
        target: sddm
        function onLoginFailed() { root.failed = "That password didn't work. Try again."; password.text = ""; password.forceActiveFocus(); shake.start() }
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
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.12
        spacing: 2
        Text {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: Math.round(root.height * 0.11); font.weight: Font.DemiBold
            color: root.ink1
            text: Qt.formatTime(new Date(), Qt.locale().timeFormat(Locale.ShortFormat).replace(/:ss/, ""))
        }
        Text {
            id: date
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: Math.round(root.height * 0.024)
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
    Column {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.52
        spacing: 14
        SequentialAnimation on x {
            id: shake; running: false
            NumberAnimation { to: card.x - 10; duration: 50 }
            NumberAnimation { to: card.x + 10; duration: 70 }
            NumberAnimation { to: card.x; duration: 50 }
        }

        Item {
            width: 96; height: 96
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle {
                id: initials
                anchors.fill: parent; radius: width / 2
                color: root.accent
                Text {
                    anchors.centerIn: parent
                    font.family: root.font; font.pixelSize: 40; font.weight: Font.DemiBold
                    color: "#0a0a0e"
                    text: (root.userRole("realName") || root.userRole("name")).slice(0, 1).toUpperCase()
                }
            }
            Image {        // the account's own picture, when it has one, in the same circle
                id: face
                anchors.fill: parent
                source: root.userRole("icon") ? "file://" + root.userRole("icon") : ""
                fillMode: Image.PreserveAspectCrop
                visible: false
            }
            Rectangle {
                anchors.fill: parent; radius: width / 2; clip: true; color: "transparent"
                visible: face.status === Image.Ready
                layer.enabled: true
                Image { anchors.fill: parent; source: face.source; fillMode: Image.PreserveAspectCrop }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.font; font.pixelSize: 20; font.weight: Font.Medium
            color: root.ink1
            text: root.userRole("realName") || root.userRole("name")
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            TextField {
                id: password
                width: 260; height: 40
                echoMode: TextInput.Password
                placeholderText: "Password"
                placeholderTextColor: root.ink3
                color: root.ink1
                font.family: root.font; font.pixelSize: 15
                leftPadding: 16; rightPadding: 16
                focus: true
                background: Rectangle {
                    radius: 20
                    color: root.glass
                    border.width: password.activeFocus ? 2 : 1
                    border.color: password.activeFocus ? root.accent : Qt.rgba(1, 1, 1, 0.14)
                }
                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                Accessible.name: "Password for " + (root.userRole("realName") || root.userRole("name"))
            }
            RoundButton {
                id: go
                width: 40; height: 40
                visible: password.text.length > 0
                onClicked: root.login()
                Accessible.name: "Sign in"
                background: Rectangle { radius: 20; color: root.accent }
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
        Row {                // another account on this computer
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6
            visible: userModel.count > 1
            Repeater {
                model: userModel
                delegate: Rectangle {
                    width: 8; height: 8; radius: 4
                    color: index === root.userIndex ? root.ink1 : Qt.rgba(1, 1, 1, 0.3)
                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: { root.userIndex = index; password.forceActiveFocus() } }
                }
            }
        }
    }

    function login() {
        if (!password.text.length) return
        root.failed = ""
        sddm.login(root.userRole("name"), password.text, root.sessionIndex)
    }

    // ── the corners: session and keyboard on the left, power on the right ─────
    component Pill: Button {
        id: pill
        property string label
        height: 32
        leftPadding: 14; rightPadding: 14
        font.family: root.font; font.pixelSize: 13
        contentItem: Text { text: pill.label; color: pill.hovered ? root.ink1 : root.ink2; font: pill.font; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 16; color: pill.hovered ? Qt.rgba(1, 1, 1, 0.14) : root.glass }
    }

    RowLayout {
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
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        spacing: 8
        Pill { label: "Restart"; visible: sddm.canReboot; onClicked: sddm.reboot() }
        Pill { label: "Shut down"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
    }

    Component.onCompleted: password.forceActiveFocus()
}
