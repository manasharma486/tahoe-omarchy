// Derived from lickintosh src/ui/topbar/notch/activities/NotificationActivity.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import qs.services

Item {
    id: root

    readonly property var _entry: NotchState.topUrgent

    RowLayout {
        anchors.fill: parent
        spacing: 12

        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: 10
            color: "#1E1E1E"
            clip: true
            Image {
                anchors.fill: parent
                anchors.margins: 6
                source: root._entry ? root._entry.icon : ""
                fillMode: Image.PreserveAspectFit
                visible: root._entry && root._entry.icon !== ""
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Text {
                Layout.fillWidth: true
                text: root._entry ? root._entry.title : ""
                color: "#FFFFFF"
                font.pixelSize: 13
                font.bold: true
                font.family: Theme.fontFamily
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: root._entry ? root._entry.subtitle : ""
                color: "#B0B0B0"
                font.pixelSize: 12
                font.family: Theme.fontFamily
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }
}
