// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23), in the style of lickintosh src/ui/settings/widgets.
import QtQuick
import qs.components
import qs.services

Rectangle {
    id: root
    property string text: ""
    property bool primary: false
    property bool destructive: false
    signal clicked()

    implicitWidth: _t.implicitWidth + 24
    implicitHeight: 28
    radius: 7
    opacity: enabled ? 1 : 0.45
    color: root.primary ? Theme.accent : (_m.containsMouse ? Theme.fillHover : Theme.fillControl)
    border.width: root.primary ? 0 : 1
    border.color: Theme.controlRim
    Behavior on color { ColorAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 100 } }

    CFText {
        id: _t
        anchors.centerIn: parent
        text: root.text
        font.pixelSize: 12
        font.weight: Font.Medium
        color: root.primary ? Theme.onAccent : (root.destructive ? "#FF6B6B" : Theme.textPrimary)
    }
    MouseArea {
        id: _m
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
