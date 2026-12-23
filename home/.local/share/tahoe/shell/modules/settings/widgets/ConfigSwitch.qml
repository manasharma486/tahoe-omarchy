// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/widgets/ConfigSwitch.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.components
import qs.services

Item {
    id: root

    property string text: ""
    property string description: ""
    property bool checked: false
    signal toggled(bool value)

    Layout.fillWidth: true
    implicitHeight: Math.max(_col.implicitHeight, _row.implicitHeight)

    Rectangle {
        anchors.fill: parent
        anchors.margins: -6
        radius: 8
        color: _mouse.containsMouse ? Theme.fillRow : "transparent"
        Behavior on color { ColorAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 120 } }
    }

    RowLayout {
        id: _row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        Column {
            id: _col
            Layout.fillWidth: true
            spacing: 2

            CFText {
                text: root.text
                font.pixelSize: 14
                color: Theme.textPrimary
                elide: Text.ElideRight
                width: parent.width
            }

            CFText {
                text: root.description
                font.pixelSize: 12
                gray: true
                visible: root.description.length > 0
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }

        Controls.CheckBox {
            id: control
            Accessible.name: root.text
            checked: root.checked
            // Let the source of truth drive the switch, including failed async changes.
            nextCheckState: function() {
                root.toggled(!root.checked)
                return root.checked ? Qt.Checked : Qt.Unchecked
            }
            indicator: Rectangle {
                implicitWidth: 46
                implicitHeight: 24
                x: control.leftPadding
                y: (control.height - height) / 2
                radius: height / 2
                color: root.checked ? Theme.accent : Theme.fillControl
                border.width: control.visualFocus ? 2 : 1
                border.color: control.visualFocus ? Theme.textPrimary : Theme.controlRim
                Rectangle {
                    width: 24
                    height: 18
                    y: 3
                    x: root.checked ? parent.width - width - 3 : 3
                    radius: height / 2
                    color: "#ffffff"
                    Behavior on x {
                        enabled: !ShellConfig.options.appearance.reduceMotion
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }
            }
        }
    }

    MouseArea {
        id: _mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
}
