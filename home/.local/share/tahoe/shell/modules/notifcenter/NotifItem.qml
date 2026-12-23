// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/topbar/statusarea/notifcenter/NotifItem.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Changes: a notification is a plain record read from Omarchy's files, so the
// action buttons, "remind me later" and the options footer are gone; the close
// button hides it locally (NotifCenterState); a click focuses the sender's
// window; the time is the notification's own; colours and fonts follow Theme.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.components.glass
import qs.components
import qs.services

BoxGlass {
    id: root

    property var  notification: null
    property bool showClose: true
    // False for the top card of a collapsed stack: the stack handles the click.
    property bool interactive: true
    property real nowMs: Date.now()

    // Right click shows the whole body.
    property bool expanded: false

    readonly property bool hovered: _hover.hovered
    readonly property string appLabel: root.notification ? NotifService.appLabel(root.notification) : ""
    readonly property string summary: root.notification ? String(root.notification.summary || "") : ""
    readonly property string body: root.notification ? String(root.notification.body || "") : ""

    implicitHeight: _row.implicitHeight + 22
    Layout.preferredHeight: implicitHeight
    height: implicitHeight

    radius: 16
    color: Theme.card

    HoverHandler { id: _hover }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
                root.expanded = !root.expanded
                return
            }
            NotifCenterState.activate(root.notification)
        }
    }

    RowLayout {
        id: _row
        anchors.left:        parent.left
        anchors.right:       parent.right
        anchors.top:         parent.top
        anchors.leftMargin:  12
        anchors.rightMargin: 12
        anchors.topMargin:   11
        spacing: 11

        NotifIcon {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: 1
            size: 34
            icon:    root.notification ? String(root.notification.appIcon || "") : ""
            appName: root.notification ? String(root.notification.app || "") : ""
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    text:            root.appLabel
                    font.pixelSize:  11
                    font.weight:     Font.Medium
                    font.family:     Theme.fontFamily
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.3
                    color:           Theme.textSecondary
                    elide:           Text.ElideRight
                    maximumLineCount: 1
                    textFormat:      Text.PlainText
                }

                Text {
                    text:           root.notification ? NotifCenterState.ago(root.notification.time, root.nowMs) : ""
                    font.pixelSize: 11
                    font.family:    Theme.fontFamily
                    color:          Theme.textSecondary
                    opacity:        root.showClose && root.hovered ? 0 : 1
                    textFormat:     Text.PlainText
                }
            }

            Text {
                Layout.fillWidth: true
                visible:         root.summary !== "" && root.summary !== root.appLabel
                text:            root.summary
                font.pixelSize:  13
                font.weight:     Font.DemiBold
                font.family:     Theme.fontFamily
                color:           Theme.textPrimary
                elide:           Text.ElideRight
                wrapMode:        Text.Wrap
                maximumLineCount: root.expanded ? 6 : 2
                textFormat:      Text.PlainText
            }

            Text {
                Layout.fillWidth: true
                visible:         root.body !== ""
                text:            root.body
                font.pixelSize:  12
                font.family:     Theme.fontFamily
                color:           Theme.textSecondary
                wrapMode:        Text.Wrap
                elide:           Text.ElideRight
                maximumLineCount: root.expanded ? 40 : 3
                textFormat:      Text.PlainText
            }
        }
    }

    Rectangle {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 8
        anchors.rightMargin: 9
        width:  20
        height: 20
        radius: 10
        visible: root.showClose && root.hovered
        color:  _closeMa.containsMouse ? Theme.fillControl : Theme.fillSubtle

        CFVI {
            anchors.centerIn: parent
            icon: "x-bold.svg"
            size: 9
            color: Theme.textPrimary
        }

        MouseArea {
            id: _closeMa
            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: NotifCenterState.dismiss(root.notification)
        }
    }
}
