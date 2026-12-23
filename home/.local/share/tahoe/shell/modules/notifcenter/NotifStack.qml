// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/topbar/statusarea/notifcenter/NotifStack.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Changes: clearing a group hides it locally (NotifCenterState) instead of
// dismissing Notification objects; colours and fonts follow Theme; motion goes
// through ShellMotion.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.components.glass
import qs.components
import qs.services

ColumnLayout {
    id: root

    property string appName: ""
    property var    items:    []
    property real   nowMs: Date.now()

    readonly property int count: root.items ? root.items.length : 0
    readonly property int cascadeOffset: 9
    property int maxVisible: 4

    property bool expanded: false
    onCountChanged: if (root.count < 2) root.expanded = false

    spacing: 6

    Item {
        id: _collapsedView
        Layout.fillWidth: true
        Layout.preferredHeight: _topCard.implicitHeight + Math.max(0, Math.min(root.count - 1, 2)) * root.cascadeOffset
        visible: !root.expanded

        Repeater {
            model: Math.max(0, Math.min(root.count, 3) - 1)
            delegate: BoxGlass {
                required property int index
                z: -(index + 1)
                width:  _collapsedView.width - ((index + 1) * 16)
                height: _topCard.implicitHeight
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: (index + 1) * root.cascadeOffset
                radius: 16
                color:  Theme.card
                opacity: 1 - (index + 1) * 0.25
            }
        }

        NotifItem {
            id: _topCard
            anchors.left:  parent.left
            anchors.right: parent.right
            anchors.top:   parent.top
            notification: root.count > 0 ? root.items[0] : null
            showClose: root.count === 1
            interactive: root.count === 1
            nowMs: root.nowMs
        }

        Rectangle {
            visible: root.count > 1
            anchors.bottom: _topCard.bottom
            anchors.right: _topCard.right
            anchors.bottomMargin: 9
            anchors.rightMargin: 11
            width:  Math.max(20, _cnt.implicitWidth + 12)
            height: 18
            radius: 9
            color:  Theme.fillControl

            Text {
                id: _cnt
                anchors.centerIn: parent
                text:           root.count.toString()
                font.pixelSize: 10
                font.weight:    Font.Bold
                font.family:    Theme.fontFamily
                color:          Theme.textPrimary
            }
        }

        MouseArea {
            anchors.fill: parent
            visible: root.count > 1
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = true
        }
    }

    ColumnLayout {
        id: _expandedView
        Layout.fillWidth: true
        spacing: 6
        visible: root.expanded

        BoxGlass {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            radius: 17
            color: Theme.card

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 7
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    text: root.appName
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.family: Theme.fontFamily
                    color: Theme.textPrimary
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }

                Rectangle {
                    Layout.preferredWidth:  _lessLabel.implicitWidth + 18
                    Layout.preferredHeight: 22
                    radius: 11
                    color:  _lessMa.containsMouse ? Theme.fillControl : Theme.fillSubtle

                    Text {
                        id: _lessLabel
                        anchors.centerIn: parent
                        text: I18n.tr("Show less")
                        font.pixelSize: 11
                        font.family: Theme.fontFamily
                        color: Theme.textPrimary
                    }

                    MouseArea {
                        id: _lessMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.expanded = false; root.maxVisible = 4 }
                    }
                }

                Rectangle {
                    Layout.preferredWidth:  22
                    Layout.preferredHeight: 22
                    radius: 11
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
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: NotifCenterState.dismissGroup(root.items)
                    }
                }
            }
        }

        Repeater {
            model: root.expanded ? Math.min(root.count, root.maxVisible) : 0
            delegate: NotifItem {
                id: _delegateItem
                required property int index
                Layout.fillWidth: true
                notification: root.items[index] || null
                nowMs: root.nowMs

                opacity: 0
                Component.onCompleted: _appearAnim.start()

                NumberAnimation {
                    id: _appearAnim
                    target: _delegateItem
                    property: "opacity"
                    to: 1
                    duration: ShellMotion.effects()
                    easing.type: Easing.OutCubic
                }
            }
        }

        BoxGlass {
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            radius: 12
            color: Theme.card
            visible: root.count > root.maxVisible

            Text {
                anchors.centerIn: parent
                text: I18n.tr("%1 more").arg(root.count - root.maxVisible)
                font.pixelSize: 11
                font.family: Theme.fontFamily
                color: Theme.textSecondary
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.maxVisible = root.count
            }
        }
    }
}
