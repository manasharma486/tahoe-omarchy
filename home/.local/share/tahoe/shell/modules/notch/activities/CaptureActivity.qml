// Derived from lickintosh src/ui/topbar/notch/activities/CaptureActivity.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import qs.services

Item {
    id: root

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            visible: MediaCaptureState.cameraActive
            spacing: 10
            Rectangle { Layout.preferredWidth: 10; Layout.preferredHeight: 10; radius: 5; color: "#4ADE80" }
            Text {
                Layout.fillWidth: true
                text: I18n.tr("Caméra : %1").replace("%1", MediaCaptureState.cameraApps.join(", "))
                color: "#FFFFFF"
                font.pixelSize: 12
                font.family: Theme.fontFamily
                wrapMode: Text.WordWrap
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: MediaCaptureState.micActive
            spacing: 10
            Rectangle { Layout.preferredWidth: 10; Layout.preferredHeight: 10; radius: 5; color: "#FBBF24" }
            Text {
                Layout.fillWidth: true
                text: I18n.tr("Micro : %1").replace("%1", MediaCaptureState.micApps.join(", "))
                color: "#FFFFFF"
                font.pixelSize: 12
                font.family: Theme.fontFamily
                wrapMode: Text.WordWrap
            }
        }

        Item { Layout.fillHeight: true }
    }
}
