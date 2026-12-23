// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the line of controls under the workspace strip. Left,
// the switch between the two views; in the middle, what has been typed to
// filter; right, what the keys do where the selection is. While a move is
// being placed (controller.picking) the line becomes the "choose a desktop"
// banner. Nothing here takes the keyboard: the filter is typed through
// OverviewWindow into controller.query, and the pill only shows it.
import QtQuick
import qs.components
import qs.components.glass

Item {
    id: bar

    required property var controller
    property real unit: 1

    readonly property var look: bar.controller.look
    readonly property bool choosing: !!bar.controller.picking
    readonly property bool typed: bar.controller.query !== ""

    // What the banner says. Remembered, so the sentence stays whole while the
    // banner fades out after the desktop has been chosen.
    property string pickKind: ""
    property string pickName: ""
    property int pickCount: 0

    readonly property string pickSentence: {
        var c = bar.controller
        if (bar.pickKind !== "group") return c.tr("Choose a desktop for %1").arg(bar.pickName)
        // The count goes in first and the name last: a name is another
        // program's text and must never be searched for a place marker.
        return String(c.tr("Choose a desktop for %1 (%2)")).split("%2").join(c.windowsText(bar.pickCount)).arg(bar.pickName)
    }

    readonly property string hintText: {
        var c = bar.controller
        if (c.drag) return c.tr("Drop on a desktop to move it there")
        // Esc steps back one thing at a time: first the filter, then the overview.
        if (bar.typed) {
            if (c.zone === "strip") return c.tr("Return goes to the desktop  ·  Ctrl+G switches the view  ·  Esc clears the filter")
            if (c.zone === "rail") return c.tr("Return brings the app forward  ·  Ctrl+Return collects its windows  ·  Esc clears the filter")
            return c.tr("Return opens  ·  Ctrl+Return moves to a desktop  ·  Esc clears the filter")
        }
        if (c.zone === "strip") return c.tr("Return goes to the desktop  ·  Ctrl+G switches the view  ·  Esc closes")
        if (c.zone === "rail") return c.tr("Return brings the app forward  ·  Ctrl+Return collects its windows  ·  Esc closes")
        return c.tr("Return opens  ·  Ctrl+Return moves to a desktop  ·  Esc closes")
    }

    readonly property string countText: {
        var c = bar.controller
        var byApp = c.view === "groups"
        var shown = byApp ? c.visibleGroups : c.visibleWindows
        var all = byApp ? c.groups : c.windows
        return c.tr("%1 of %2").arg(shown ? shown.length : 0).arg(all ? all.length : 0)
    }

    implicitHeight: Math.round(40 * bar.unit)

    function u(n) {
        return Math.round(n * bar.unit)
    }

    // Text sizes follow the unit too, but never below what can be read.
    function px(n) {
        return Math.max(10, Math.round(n * bar.unit))
    }

    function rememberPick() {
        var p = bar.controller.picking
        if (!p) return
        bar.pickKind = String(p.kind || "")
        bar.pickName = String(p.name || "")
        bar.pickCount = Number(p.count) || 0
    }

    Component.onCompleted: bar.rememberPick()

    Connections {
        target: bar.controller
        function onPickingChanged() { bar.rememberPick() }
    }

    // ---- The controls ------------------------------------------------------
    Item {
        id: controls
        anchors.fill: parent
        opacity: bar.choosing ? 0 : 1
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: bar.look.swift; easing.type: Easing.OutCubic } }

        // Left: the two views.
        Rectangle {
            id: viewSwitch
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: segments.width + 2 * bar.u(3)
            height: segments.height + 2 * bar.u(3)
            radius: height / 2
            color: bar.look.control
            border.width: 1
            border.color: bar.look.panelRim

            // A click between the segments is not a click on the desktop.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            Row {
                id: segments
                anchors.centerIn: parent
                spacing: bar.u(2)

                PillButton {
                    look: bar.look
                    unit: bar.unit
                    plain: true
                    glyph: "grid"
                    text: bar.controller.tr("Windows")
                    checked: bar.controller.view === "windows"
                    onClicked: bar.controller.setView("windows")
                }

                PillButton {
                    look: bar.look
                    unit: bar.unit
                    plain: true
                    glyph: "stack"
                    text: bar.controller.tr("App Groups")
                    checked: bar.controller.view === "groups"
                    onClicked: bar.controller.setView("groups")
                }
            }
        }

        // Centre: what has been typed. Display only; the keys arrive in
        // OverviewWindow and go to controller.query. Centred on the toolbar
        // itself, and pushed right only if the view switch would be in the way.
        Item {
            id: filterPill

            readonly property real wanted: Math.max(bar.u(220), Math.min(bar.u(380), Math.round(bar.width * 0.3)))
            readonly property real leftEdge: viewSwitch.width + bar.u(12)
            property color rim: bar.controller.filtering ? bar.look.accent : bar.look.panelRim

            Behavior on rim { ColorAnimation { duration: bar.look.quick } }

            x: Math.max(Math.round((bar.width - filterPill.width) / 2), filterPill.leftEdge)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(bar.u(120), Math.min(filterPill.wanted, bar.width - filterPill.leftEdge))
            height: bar.u(34)

            BoxGlass {
                anchors.fill: parent
                radius: filterPill.height / 2
                color: bar.look.panel
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: "transparent"
                border.width: 1
                border.color: filterPill.rim
            }

            // A click on the pill is not a click on the desktop.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            Glyph {
                id: lens
                anchors.left: parent.left
                anchors.leftMargin: bar.u(12)
                anchors.verticalCenter: parent.verticalCenter
                kind: "search"
                size: bar.u(14)
                color: bar.look.textDim
            }

            Rectangle {
                id: clearButton
                anchors.right: parent.right
                anchors.rightMargin: bar.u(7)
                anchors.verticalCenter: parent.verticalCenter
                width: bar.u(20)
                height: width
                radius: width / 2
                visible: bar.typed
                color: clearArea.containsMouse ? bar.look.controlHover : "transparent"

                Glyph {
                    anchors.centerIn: parent
                    kind: "close"
                    size: bar.u(9)
                    color: bar.look.textDim
                }

                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.controller.clearQuery()
                }
            }

            CFText {
                id: matches
                anchors.right: clearButton.left
                anchors.rightMargin: bar.u(6)
                anchors.verticalCenter: parent.verticalCenter
                visible: bar.typed
                text: bar.countText
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: bar.px(12)
                color: bar.look.textDim
            }

            Item {
                id: field
                x: lens.x + lens.width + bar.u(8)
                width: Math.max(0, (bar.typed ? matches.x - bar.u(8) : filterPill.width - bar.u(12)) - field.x)
                height: parent.height

                CFText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    visible: !bar.typed
                    text: bar.controller.tr("Type to filter")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: bar.px(14)
                    color: bar.look.textFaint
                }

                // The typed text: plain text, elided on the left so its end
                // stays in view. A space is drawn as a no-break space, so the
                // caret also moves when the last thing typed was a space.
                CFText {
                    id: typedText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, field.width - caret.width - bar.u(3)))
                    visible: bar.typed
                    text: bar.controller.query.split(" ").join("\u00A0")
                    textFormat: Text.PlainText
                    elide: Text.ElideLeft
                    maximumLineCount: 1
                    font.pixelSize: bar.px(14)
                    color: bar.look.text
                }

                Rectangle {
                    id: caret
                    x: typedText.width + bar.u(2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(1, bar.u(2))
                    height: bar.u(16)
                    radius: width / 2
                    visible: bar.typed
                    color: bar.look.accent
                }
            }
        }

        // Right: what the keys do where the selection is.
        CFText {
            id: hints

            readonly property real room: bar.width - (filterPill.x + filterPill.width) - bar.u(20)

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, hints.room))
            visible: bar.width >= bar.u(980) && hints.room >= bar.u(160)
            horizontalAlignment: Text.AlignRight
            text: bar.hintText
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: bar.px(12)
            color: bar.look.textDim
        }
    }

    // ---- While a move is being placed: choose a desktop ----------------------
    Item {
        id: banner
        anchors.centerIn: parent
        width: Math.min(bar.width, bannerRow.width + 2 * bar.u(14))
        height: bar.u(34)
        opacity: bar.choosing ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: bar.look.swift; easing.type: Easing.OutCubic } }

        BoxGlass {
            anchors.fill: parent
            radius: banner.height / 2
            color: bar.look.panel
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: bar.look.accentSoft
            border.width: 1
            border.color: bar.look.accent
        }

        // A click on the banner is not a click on the desktop.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Row {
            id: bannerRow
            anchors.centerIn: parent
            spacing: bar.u(10)

            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                kind: "stack"
                size: bar.u(14)
                color: bar.look.accent
            }

            CFText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.round(bar.width * 0.46))
                text: bar.pickSentence
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: bar.px(13.5)
                font.weight: Font.DemiBold
                color: bar.look.text
            }

            // A number key moves the windows at once (OverviewWindow), so the
            // hint must not tell anyone to press Return after it.
            CFText {
                anchors.verticalCenter: parent.verticalCenter
                visible: bar.width >= bar.u(760)
                text: bar.controller.tr("arrows then Return, or press 1–9")
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: bar.px(12)
                color: bar.look.textDim
            }

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                look: bar.look
                unit: 0.9 * bar.unit
                text: bar.controller.tr("Cancel")
                onClicked: bar.controller.cancelPick()
            }
        }
    }
}
