// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the short message at the bottom of the overview. It
// says what a move did ("Moved 2 windows to Desktop 3") and, when the move can
// be taken back, offers Undo. It only shows controller.toast: the controller
// decides what is said and how long it stays. It sizes itself; the parent only
// places it. Nothing here takes the keyboard (Ctrl+Z is handled by
// OverviewWindow).
import QtQuick
import qs.components
import qs.components.glass

Item {
    id: note

    required property var controller
    property real unit: 1

    readonly property var look: note.controller.look
    readonly property bool wanted: !!note.controller.toast

    // What the capsule says. Remembered, so it stays whole while fading out.
    property string message: ""
    property bool offersUndo: false
    // How far below its place the capsule waits before it rises into view.
    property real lift: note.wanted ? 0 : note.u(10)

    Behavior on lift { NumberAnimation { duration: note.look.swift; easing.type: Easing.OutCubic } }

    implicitWidth: row.width + 2 * note.u(14)
    implicitHeight: note.u(40)
    width: implicitWidth
    height: implicitHeight
    opacity: note.wanted ? 1 : 0
    visible: opacity > 0.01

    Behavior on opacity { NumberAnimation { duration: note.look.swift; easing.type: Easing.OutCubic } }

    function u(n) {
        return Math.round(n * note.unit)
    }

    // Text sizes follow the unit too, but never below what can be read.
    function px(n) {
        return Math.max(10, Math.round(n * note.unit))
    }

    function remember() {
        var t = note.controller.toast
        if (!t) return
        note.message = String(t.text || "")
        note.offersUndo = t.undo === true
    }

    Component.onCompleted: note.remember()

    Connections {
        target: note.controller
        function onToastChanged() { note.remember() }
    }

    // The capsule rises inside the item; the item itself keeps its place and
    // size, so whoever anchors it is not disturbed.
    Item {
        id: capsule
        y: note.lift
        width: note.width
        height: note.height

        // A soft shadow, peeking out below.
        Rectangle {
            x: note.u(4)
            y: note.u(4)
            width: parent.width - 2 * note.u(4)
            height: parent.height
            radius: height / 2
            color: note.look.shadow
        }

        // Solid enough to read on top of any window preview.
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: note.look.card
        }

        BoxGlass {
            anchors.fill: parent
            radius: capsule.height / 2
            color: note.look.panel
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: 1
            border.color: note.look.panelRim
        }

        // A click on the message is not a click on the desktop.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: note.u(10)

            // The controller builds the message from its own words and the
            // names of desktops; it is shown as plain text all the same.
            CFText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, note.u(520))
                text: note.message
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: note.px(13.5)
                color: note.look.text
            }

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: note.offersUndo
                look: note.look
                unit: 0.9 * note.unit
                primary: true
                text: note.controller.tr("Undo")
                onClicked: note.controller.undo()
            }

            CFText {
                anchors.verticalCenter: parent.verticalCenter
                visible: note.offersUndo
                text: note.controller.tr("Ctrl+Z")
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: note.px(11.5)
                color: note.look.textDim
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: note.u(20)
                height: width
                radius: width / 2
                color: dismissArea.containsMouse ? note.look.controlHover : "transparent"

                Glyph {
                    anchors.centerIn: parent
                    kind: "close"
                    size: note.u(9)
                    color: note.look.textDim
                }

                MouseArea {
                    id: dismissArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: note.controller.dismissToast()
                }
            }
        }
    }
}
