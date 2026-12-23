// Derived from lickintosh src/ui/topbar/notch/activities/GameModeActivity.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import qs.services

Item {
    id: root

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 10

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: I18n.tr("Game Mode actif")
            color: "#FFFFFF"
            font.pixelSize: 13
            font.family: Theme.fontFamily
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: I18n.tr("Animations, flou et ombres désactivés")
            color: "#8A8A8A"
            font.pixelSize: 11
            font.family: Theme.fontFamily
        }

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            Layout.preferredWidth: 120
            Layout.preferredHeight: 30
            radius: 15
            color: "#4A1E1E"
            Text { anchors.centerIn: parent; text: I18n.tr("Désactiver"); color: "#FF6B6B"; font.pixelSize: 12; font.family: Theme.fontFamily }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: GameMode.disable() }
        }
    }
}
