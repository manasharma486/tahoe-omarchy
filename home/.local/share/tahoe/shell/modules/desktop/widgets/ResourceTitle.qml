// Derived from lickintosh src/ui/widgets/ResourceTitle.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import qs.services
import Quickshell

Row {
    id: root

    property var look: null
    property string title: ""
    property color tint: "#30d158"
    property bool showTime: false

    spacing: 6

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: 14
        height: 10
        radius: 3
        color: root.tint
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: root.title
        color: root.look ? root.look.primary : "#ffffff"
        font.pixelSize: 13
        font.weight: Font.Bold
        font.family: Theme.fontFamily
        renderType: Text.NativeRendering
    }

    readonly property string updated: "Updated " + Qt.formatTime(clock.date, "hh:mm")
}
