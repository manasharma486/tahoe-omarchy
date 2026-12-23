// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the selection ring. Put it inside the item it marks;
// it fills that item and draws just outside it, in the accent colour, with a
// gap, the way a macOS focus ring does. `shown` says the item is the selected
// one, `strong` that its zone has the keyboard (a selection in another zone
// stays visible, but quieter).
import QtQuick
import qs.services

Item {
    id: ring

    property bool shown: false
    property bool strong: true
    // Corner radius of the item being marked.
    property real radius: 12
    property real gap: 3
    property real thickness: 3
    property color color: Theme.accent

    readonly property real reach: ring.gap + ring.thickness

    anchors.fill: parent
    anchors.margins: -ring.reach
    opacity: ring.shown ? (ring.strong ? 1 : 0.42) : 0
    visible: opacity > 0.01

    Behavior on opacity { NumberAnimation { duration: ShellMotion.effects(0.6); easing.type: Easing.OutCubic } }

    // A soft halo, so the ring also reads on a busy preview.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: ring.radius + ring.reach + 3
        color: "transparent"
        border.width: 3
        border.color: Qt.rgba(ring.color.r, ring.color.g, ring.color.b, 0.26)
        visible: ring.strong
        antialiasing: true
    }

    Rectangle {
        anchors.fill: parent
        radius: ring.radius + ring.reach
        color: "transparent"
        border.width: ring.thickness
        border.color: ring.color
        antialiasing: true
    }
}
