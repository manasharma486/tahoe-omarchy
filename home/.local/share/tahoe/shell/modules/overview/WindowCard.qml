// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: one window in the grid. A preview box that keeps the
// window's own shape (WindowThumbnail: an isolated capture of that window, or
// its app icon) and one caption line under it: icon, app, title, desktop. A
// click brings the window to the front; dragging the card onto a workspace
// tile, or "Move…", sends it to another desktop. WindowGrid places the card and
// tells it whether it is selected and whether it may hold a preview.
import QtQuick
import qs.components

Item {
    id: card

    required property var controller
    property real unit: 1
    // The window record (model.js). Null for a moment when its window is gone.
    property var record: null
    // Its index among the cards shown (the controller's gridItems); -1 when it
    // is not one of them (filtered out).
    property int place: -1
    // { x, y, width, height, thumbHeight } from layout.js, relative to the
    // grid's area, which starts at (originX, originY) in the parent.
    property var cell: null
    property real originX: 0
    property real originY: 0
    property bool selected: false
    // The grid this card is in has the keyboard.
    property bool gridFocused: false
    // The workspace whose windows stand out. 0: none.
    property int spotlight: 0
    // Say which desktop the window is on.
    property bool showDesktop: true
    // May hold a preview now; may try one while it is not known yet whether
    // previews work at all.
    property bool capture: false
    property bool probe: false
    // Changes of place glide (the grid turns this on once it has settled).
    property bool animated: false

    // ---- Look ---------------------------------------------------------------
    readonly property var look: card.controller ? card.controller.look : null
    readonly property int quick: card.look ? card.look.quick : 0
    readonly property int swift: card.look ? card.look.swift : 0
    readonly property int glideTime: card.look ? card.look.move : 0
    readonly property var glideCurve: card.look ? card.look.spatialCurve : [0.2, 0, 0, 1, 1, 1]
    readonly property int corner: Math.round(12 * card.unit)
    // Text stays readable on a small screen.
    readonly property int textSize: Math.max(11, Math.round(13 * card.unit))
    readonly property color rimColor: {
        if (!card.look) return "transparent"
        var c = card.look.cardRim
        return card.hovered ? card.look.alpha(c, Math.min(1, c.a * 1.9)) : c
    }

    // ---- State --------------------------------------------------------------
    readonly property bool shown: card.place >= 0 && !!card.cell && !!card.record
    // A card that just appeared takes its place at once, then fades in; only
    // after that do changes of place glide.
    property bool arrived: false
    readonly property bool glide: card.animated && card.arrived
    readonly property bool hovered: card.shown && card.enabled && (area.containsMouse || movePill.hovered)
    // The left button's press in progress: where it began, whether it travelled
    // too far to be a click, and whether the controller took it as a drag.
    property real pressX: 0
    property real pressY: 0
    property bool pressArmed: false
    property bool pressMoved: false
    property bool dragActive: false
    readonly property bool dragging: card.dragActive && !!card.controller && card.controller.drag !== null
    readonly property bool picking: !!card.controller && card.controller.picking !== null
    // This window is among those being dragged, or a desktop is being chosen for it.
    readonly property bool inCargo: {
        var cargo = card.controller ? card.controller.cargo : null
        var r = card.record
        if (!cargo || !r || typeof cargo.length !== "number") return false
        for (var i = 0; i < cargo.length; i++) {
            if (cargo[i] && cargo[i].address === r.address) return true
        }
        return false
    }
    // Steps back: not what is being placed, or not on the desktop pointed at.
    readonly property bool dimmed: {
        var r = card.record
        if (!r || !card.controller) return false
        if (card.controller.cargo) return !card.inCargo
        if (card.spotlight !== 0) return r.minimized === true || r.workspace !== card.spotlight
        return false
    }
    readonly property bool offerMove: card.shown && !!card.controller
                                      && card.controller.drag === null && card.controller.picking === null
                                      && (card.hovered || (card.selected && card.gridFocused))
                                      && card.width >= moveButton.width + 2 * Math.round(8 * card.unit)
                                      && card.boxHeight >= moveButton.height + 2 * Math.round(8 * card.unit)

    // ---- What it says (untrusted strings: shown as plain text only) --------
    readonly property string nameString: card.record && card.record.name ? String(card.record.name) : ""
    readonly property string titleString: card.record && card.record.title ? String(card.record.title) : ""
    readonly property bool titleShown: card.titleString !== "" && card.titleString !== card.nameString
    readonly property string iconSource: card.record && typeof card.record.icon === "string" ? card.record.icon : ""
    // The desktop the window is on, or that it is minimized.
    readonly property string capsuleString: {
        var r = card.record
        if (!r || !card.controller) return ""
        if (r.minimized === true) return card.controller.tr("Minimized")
        if (!card.showDesktop) return ""
        var label = r.workspaceLabel !== undefined && r.workspaceLabel !== null ? String(r.workspaceLabel) : ""
        if (label === "") return ""
        var monitor = r.monitor ? String(r.monitor) : ""
        if (monitor !== "" && monitor !== card.controller.screenName) return monitor + " \u00b7 " + label
        return label
    }

    // ---- Geometry -----------------------------------------------------------
    function num(value) {
        var n = Number(value)
        return isFinite(n) ? n : 0
    }

    // The caption line keeps its height; the preview box takes the rest, also
    // while the card is on its way to another size.
    readonly property real captionHeight: {
        var c = card.cell
        if (!c) return Math.round(40 * card.unit)
        var thumb = card.num(c.thumbHeight)
        if (thumb <= 0) return Math.round(40 * card.unit)
        return Math.max(0, card.num(c.height) - thumb)
    }
    readonly property real boxHeight: Math.max(0, card.height - card.captionHeight)

    x: card.cell ? card.originX + card.num(card.cell.x) : 0
    y: card.cell ? card.originY + card.num(card.cell.y) : 0
    width: card.cell ? Math.max(0, card.num(card.cell.width)) : 0
    height: card.cell ? Math.max(0, card.num(card.cell.height)) : 0
    visible: card.shown
    opacity: !card.arrived ? 0 : (card.dragging ? 0.45 : (card.dimmed ? 0.38 : 1))

    Behavior on x {
        enabled: card.glide
        NumberAnimation { duration: card.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: card.glideCurve }
    }
    Behavior on y {
        enabled: card.glide
        NumberAnimation { duration: card.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: card.glideCurve }
    }
    Behavior on width {
        enabled: card.glide
        NumberAnimation { duration: card.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: card.glideCurve }
    }
    Behavior on height {
        enabled: card.glide
        NumberAnimation { duration: card.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: card.glideCurve }
    }
    Behavior on opacity {
        NumberAnimation { duration: card.swift; easing.type: Easing.OutCubic }
    }

    // Runs a moment after the card got its place, so that the place is taken
    // without a glide and the fade starts from there.
    function settle() {
        card.arrived = card.shown
    }

    onShownChanged: {
        if (card.shown) Qt.callLater(card.settle)
        else card.arrived = false
    }

    Component.onCompleted: if (card.shown) Qt.callLater(card.settle)

    // A card that goes away in the middle of its own drag must not leave it hanging.
    Component.onDestruction: if (card.dragActive && card.controller) card.controller.endDrag(false)

    // ---- The preview box ---------------------------------------------------
    Item {
        id: box

        width: card.width
        height: card.boxHeight
        scale: card.hovered && !card.dragging ? 1.015 : 1

        Behavior on scale { NumberAnimation { duration: card.quick; easing.type: Easing.OutCubic } }

        // Two soft shadows: plain rectangles, cheap with many cards. A card
        // that steps back loses them, or they would show through it.
        Item {
            anchors.fill: parent
            opacity: card.dimmed || card.dragging ? 0 : 1

            Behavior on opacity { NumberAnimation { duration: card.swift; easing.type: Easing.OutCubic } }

            // 9 down, 8 larger.
            Rectangle {
                x: -Math.round(4 * card.unit)
                y: Math.round(5 * card.unit)
                width: parent.width + 2 * Math.round(4 * card.unit)
                height: parent.height + 2 * Math.round(4 * card.unit)
                radius: card.corner + Math.round(4 * card.unit)
                color: card.look ? card.look.alpha(card.look.shadow, card.look.shadow.a * 0.30) : "transparent"
            }

            // 3 down, 2 larger.
            Rectangle {
                x: -Math.round(1 * card.unit)
                y: Math.round(2 * card.unit)
                width: parent.width + 2 * Math.round(1 * card.unit)
                height: parent.height + 2 * Math.round(1 * card.unit)
                radius: card.corner + Math.round(1 * card.unit)
                color: card.look ? card.look.alpha(card.look.shadow, card.look.shadow.a * 0.55) : "transparent"
            }
        }

        // Rounds its own corners, greys a minimized window, takes no input.
        WindowThumbnail {
            anchors.fill: parent
            controller: card.controller
            record: card.record
            capture: card.capture && card.shown
            probe: card.probe
            live: card.shown && (card.selected || card.hovered)
            radius: card.corner
        }

        // A hairline around the preview, stronger under the pointer.
        Rectangle {
            anchors.fill: parent
            radius: card.corner
            color: "transparent"
            border.width: 1
            border.color: card.rimColor
            antialiasing: true

            Behavior on border.color { ColorAnimation { duration: card.quick } }
        }

        // While a desktop is being chosen: the windows that will move.
        Rectangle {
            anchors.fill: parent
            visible: card.inCargo && card.picking
            radius: card.corner
            color: "transparent"
            border.width: Math.max(1, Math.round(1.5 * card.unit))
            border.color: card.look ? card.look.accent : "transparent"
            antialiasing: true
        }

        FocusRing {
            shown: card.selected
            strong: card.gridFocused
            radius: card.corner
        }
    }

    // ---- The caption: marks, icon, app, title, desktop ---------------------
    Item {
        id: caption

        readonly property int inset: Math.round(3 * card.unit)
        readonly property int gap: Math.round(7 * card.unit)
        // The dots and the icon, with the space after them.
        readonly property real lead: marks.width > 0 ? marks.width + caption.gap : 0
        readonly property real room: Math.max(0, caption.width - 2 * caption.inset)
        // On a narrow card the capsule gives way before the name does.
        readonly property bool capsuleFits: card.capsuleString !== ""
                                            && caption.room - caption.lead - capsule.width - caption.gap >= Math.round(44 * card.unit)
        readonly property real textRoom: Math.max(0, caption.room - caption.lead - (caption.capsuleFits ? capsule.width + caption.gap : 0))

        y: box.height
        width: card.width
        height: Math.max(0, card.height - box.height)

        Row {
            id: marks

            x: caption.inset
            anchors.verticalCenter: parent.verticalCenter
            spacing: Math.round(6 * card.unit)

            // The window that has the focus.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: card.record ? card.record.active === true : false
                width: Math.round(6 * card.unit)
                height: width
                radius: width / 2
                color: card.look ? card.look.accent : "transparent"
                antialiasing: true
            }

            // A window that wants attention.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: card.record ? card.record.urgent === true : false
                width: Math.round(6 * card.unit)
                height: width
                radius: width / 2
                color: card.look ? card.look.urgent : "transparent"
                antialiasing: true
            }

            Image {
                id: appIcon

                anchors.verticalCenter: parent.verticalCenter
                visible: card.iconSource !== "" && appIcon.status !== Image.Error
                width: Math.round(20 * card.unit)
                height: appIcon.width
                source: card.iconSource
                sourceSize.width: 64
                sourceSize.height: 64
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
            }
        }

        // The name is never squeezed out by the title: it takes what it needs,
        // the title what is left.
        CFText {
            id: nameText

            x: caption.inset + caption.lead
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(nameText.implicitWidth, caption.textRoom)
            text: card.nameString
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: card.textSize
            font.weight: Font.DemiBold
            color: card.look ? card.look.text : "transparent"
        }

        CFText {
            id: titleText

            readonly property real offset: nameText.width > 0 ? nameText.width + caption.gap : 0
            readonly property real leftover: caption.textRoom - titleText.offset

            x: nameText.x + titleText.offset
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, titleText.leftover)
            visible: card.titleShown && titleText.leftover >= Math.round(28 * card.unit)
            text: card.titleShown ? card.titleString : ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: card.textSize
            color: card.look ? card.look.textDim : "transparent"
        }

        Rectangle {
            id: capsule

            anchors.right: parent.right
            anchors.rightMargin: caption.inset
            anchors.verticalCenter: parent.verticalCenter
            visible: caption.capsuleFits
            height: Math.round(18 * card.unit)
            width: Math.max(capsule.height, Math.round(capsuleText.implicitWidth + 12 * card.unit))
            radius: capsule.height / 2
            color: card.look ? card.look.control : "transparent"

            CFText {
                id: capsuleText

                anchors.centerIn: parent
                text: card.capsuleString
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: Math.max(10, Math.round(11 * card.unit))
                font.weight: Font.Medium
                color: card.look ? card.look.textDim : "transparent"
            }
        }
    }

    // ---- Pointer ------------------------------------------------------------
    // Pointing selects (the controller only lets a pointer that really moved do
    // so), a click brings the window to the front, a press that travels starts
    // a drag towards a workspace tile. Every button is taken, so that a right
    // click on a window does not land on the backdrop and close the overview;
    // only the left one does anything.
    MouseArea {
        id: area

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        preventStealing: true
        cursorShape: card.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

        onPressed: function(mouse) {
            if (mouse.button !== Qt.LeftButton) return
            card.pressX = mouse.x
            card.pressY = mouse.y
            card.pressArmed = true
            card.pressMoved = false
            card.dragActive = false
        }

        onPositionChanged: function(mouse) {
            if (!card.controller || !card.record) return
            var p = area.mapToItem(null, mouse.x, mouse.y)
            if (!area.pressed) {
                card.controller.hoverGrid(card.place, p.x, p.y)
                return
            }
            if (!card.pressArmed) return
            if (card.dragActive) {
                card.controller.moveDrag(p.x, p.y)
                return
            }
            if (card.pressMoved) return
            if (Math.abs(mouse.x - card.pressX) + Math.abs(mouse.y - card.pressY) <= 10 * card.unit) return
            // Too far to be a click, whether or not the drag is taken.
            card.pressMoved = true
            card.dragActive = card.controller.beginDrag([card.record], card.nameString, card.iconSource, p.x, p.y) === true
        }

        onReleased: function(mouse) {
            if (mouse.button !== Qt.LeftButton) return
            card.pressArmed = false
            if (!card.dragActive) return
            card.dragActive = false
            if (card.controller) card.controller.endDrag(true)
        }

        onCanceled: {
            var was = card.dragActive
            card.pressArmed = false
            card.pressMoved = false
            card.dragActive = false
            if (was && card.controller) card.controller.endDrag(false)
        }

        onClicked: function(mouse) {
            if (mouse.button !== Qt.LeftButton) return
            // The release that ends a drag is not a click.
            if (card.pressMoved) {
                card.pressMoved = false
                return
            }
            if (!card.controller || !card.record || !card.shown) return
            if (card.controller.picking !== null || card.controller.drag !== null) return
            card.controller.activateWindow(card.record)
        }

        // "Move…": the same move as a drag, for one click (the keyboard has
        // Ctrl+Return): choose a desktop for this window. Inside the card's
        // area, so the card stays pointed at while the pointer is on it.
        Item {
            id: moveButton

            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Math.round(8 * card.unit)
            anchors.rightMargin: Math.round(8 * card.unit)
            width: movePill.implicitWidth
            height: movePill.implicitHeight
            opacity: card.offerMove ? 1 : 0
            visible: moveButton.opacity > 0.01

            Behavior on opacity { NumberAnimation { duration: card.quick; easing.type: Easing.OutCubic } }

            // A solid chip, so the button reads on any preview: the card colour
            // rather than look.badge, which the button's text (look.text, dark
            // in a light theme) would not read on.
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: card.look ? card.look.card : "transparent"
            }

            PillButton {
                id: movePill

                anchors.fill: parent
                look: card.look
                unit: 0.9 * card.unit
                text: card.controller ? card.controller.tr("Move…") : ""
                onClicked: {
                    if (!card.controller || !card.shown) return
                    if (card.controller.picking !== null || card.controller.drag !== null) return
                    card.controller.selectGrid(card.place)
                    card.controller.beginPick("window")
                }
            }
        }
    }
}
