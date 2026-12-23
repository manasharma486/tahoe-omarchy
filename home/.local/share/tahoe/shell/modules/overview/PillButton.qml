// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the one button shape of the overview (segments, "Undo",
// "Collect…", "Cancel"), so every view draws the same control. It takes no
// keyboard focus; the keys are handled by OverviewWindow.
//   look: controller.look     unit: the layout unit
//   primary: accent fill      plain: no fill until hovered      checked: a selected segment
import QtQuick
import qs.components
import qs.services

Item {
    id: pill

    property var look: null
    property real unit: 1
    property string text: ""
    // Optional Glyph kind drawn before the text.
    property string glyph: ""
    property bool primary: false
    property bool plain: false
    property bool checked: false
    readonly property bool hovered: area.containsMouse && pill.enabled
    readonly property bool down: area.pressed && pill.enabled

    signal clicked()

    implicitHeight: Math.round(28 * pill.unit)
    implicitWidth: Math.round(row.implicitWidth + 24 * pill.unit)
    opacity: pill.enabled ? 1 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: {
            if (!pill.look) return "transparent"
            if (pill.primary) return pill.hovered ? Qt.lighter(pill.look.accent, 1.12) : pill.look.accent
            if (pill.checked) return pill.look.controlOn
            if (pill.hovered) return pill.look.controlHover
            return pill.plain ? "transparent" : pill.look.control
        }
        border.width: pill.primary || pill.plain ? 0 : 1
        border.color: pill.look ? pill.look.panelRim : "transparent"
        scale: pill.down ? 0.97 : 1

        Behavior on color { ColorAnimation { duration: pill.look ? pill.look.quick : 0 } }
        Behavior on scale { NumberAnimation { duration: pill.look ? pill.look.quick : 0; easing.type: Easing.OutCubic } }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Math.round(6 * pill.unit)

        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            visible: pill.glyph !== ""
            kind: pill.glyph !== "" ? pill.glyph : "plus"
            size: Math.round(12 * pill.unit)
            color: label.color
        }

        CFText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            visible: pill.text !== ""
            text: pill.text
            textFormat: Text.PlainText
            maximumLineCount: 1
            font.pixelSize: Math.round(12.5 * pill.unit)
            font.weight: Font.Medium
            color: !pill.look ? Theme.textPrimary : (pill.primary ? pill.look.onAccent : pill.look.text)
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: pill.clicked()
    }
}
