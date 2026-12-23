// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import qs.services

Rectangle {
    id: bar
    required property WidgetSelection selection
    visible: selection.selected.length > 0 && !selection.active && !WidgetState.layoutLocked
    color: Theme.isLight ? "#f6f7fafd" : "#f51f2026"
    radius: 20
    border.width: 1
    border.color: Theme.panelRim
    implicitWidth: actions.width + 24
    implicitHeight: 42

    component Action: Rectangle {
        id: button
        property string label
        property bool primary: false
        signal clicked()
        width: caption.implicitWidth + 22
        height: 30
        radius: 15
        color: primary ? Theme.accent : hover.containsMouse ? Theme.fillControl : Theme.card
        Text {
            id: caption
            anchors.centerIn: parent
            text: button.label
            textFormat: Text.PlainText
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Medium
            color: button.primary ? (Theme.luma(Theme.accent) > 0.53 ? "#10141b" : "white") : Theme.textPrimary
        }
        MouseArea {
            id: hover
            hoverEnabled: true
            anchors.fill: parent
            onClicked: button.clicked()
            cursorShape: Qt.PointingHandCursor
        }
    }
    Row {
        id: actions
        spacing: 7
        anchors.centerIn: parent
        Text {
            height: 30
            leftPadding: 6; rightPadding: 5
            verticalAlignment: Text.AlignVCenter
            text: bar.selection.selected.length === 1 ? "Ctrl-click to select more" : bar.selection.selected.length + " selected"
            font.family: Theme.fontFamily
            font.pixelSize: 13
            color: Theme.textPrimary
        }
        Action {
            visible: bar.selection.selected.length > 1
            primary: true
            label: bar.selection.wholeGroup ? "Ungroup" : "Group"
            onClicked: bar.selection.group()
        }
        Action {
            label: "Done"
            onClicked: bar.selection.clear()
        }
    }
}
