// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23), in the style of lickintosh src/ui/settings/widgets.
pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.services

// A row of mutually exclusive choices. model: [{ id, label }].
Rectangle {
    id: root
    property var model: []
    property string current: ""
    signal picked(string id)

    implicitWidth: _row.implicitWidth + 4
    implicitHeight: 28
    radius: 8
    color: Theme.fillControl
    border.width: 1
    border.color: Theme.controlRim
    opacity: enabled ? 1 : 0.45

    Row {
        id: _row
        anchors.centerIn: parent
        spacing: 2
        Repeater {
            model: root.model
            Rectangle {
                id: _seg
                required property var modelData
                readonly property bool active: root.current === _seg.modelData.id
                width: _lbl.implicitWidth + 20
                height: 24
                radius: 6
                color: _seg.active ? Theme.accent : (_sm.containsMouse ? Theme.fillHover : "transparent")
                CFText {
                    id: _lbl
                    anchors.centerIn: parent
                    text: _seg.modelData.label
                    font.pixelSize: 12
                    color: _seg.active ? Theme.onAccent : Theme.textPrimary
                }
                MouseArea {
                    id: _sm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (!_seg.active) root.picked(_seg.modelData.id)
                }
            }
        }
    }
}
