// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: one app in the rail of the groups view: a little stack
// of its windows standing at an angle, as in Stage Manager, with the app's
// icon, its name and how many windows it has. A click selects the app (its
// windows then fill the stage), a double click brings it to the front, and
// dragging the pile onto a workspace tile asks the controller to collect its
// windows there. The pile moves nothing itself and takes no keyboard focus.
import QtQuick
import qs.components

Item {
    id: pile

    required property var controller
    property real unit: 1
    // The app group (model.js). Null for the moment in which a snapshot is
    // being replaced: every binding below copes with that.
    property var group: null
    // Its index in controller.visibleGroups, -1 when unknown.
    property int place: -1
    property bool selected: false
    // The front window may hold a preview now (GroupsView keeps the budget and
    // knows whether the pile is on screen).
    property bool capture: false
    // How far above and below itself the pile still takes the pointer. The
    // rail gives half the space between two piles, so a click that lands
    // between them is not a click on the desktop behind.
    property real reach: 0

    // ---- Look ---------------------------------------------------------------
    readonly property var look: pile.controller ? pile.controller.look : null
    readonly property int quick: pile.look ? pile.look.quick : 0
    readonly property int swift: pile.look ? pile.look.swift : 0
    readonly property int corner: Math.round(9 * pile.unit)
    readonly property int plateCorner: Math.round(16 * pile.unit)

    // ---- State --------------------------------------------------------------
    readonly property bool hovered: area.containsMouse
    // The rail has the keyboard.
    readonly property bool railFocused: !!pile.controller && pile.controller.zone === "rail"
    // The press in progress: where it started, whether it travelled too far to
    // be a click, and whether the controller took it as a drag.
    property real pressX: 0
    property real pressY: 0
    property bool pressMoved: false
    property bool dragActive: false
    readonly property bool lifted: pile.dragActive && !!pile.controller
                                   && pile.controller.drag !== null && pile.controller.drag !== undefined
    // The pile stands at an angle and turns towards the user when it is
    // pointed at or selected; pointing at it also fans its windows out a little.
    property real tilt: pile.hovered || pile.selected ? 8 : 20
    property real fan: pile.hovered ? 1.5 : 1

    Behavior on tilt { NumberAnimation { duration: pile.swift; easing.type: Easing.OutCubic } }
    Behavior on fan { NumberAnimation { duration: pile.swift; easing.type: Easing.OutCubic } }

    // ---- What the record says (untrusted strings: plain text only) ----------
    readonly property var frontRecord: {
        var list = pile.group ? pile.group.windows : null
        return list && list.length > 0 && list[0] ? list[0] : null
    }
    readonly property int total: {
        var n = pile.group ? Number(pile.group.count) : 0
        return isFinite(n) && n > 0 ? Math.round(n) : 0
    }
    // Windows drawn behind the front one.
    readonly property int sheets: Math.max(0, Math.min(2, pile.total - 1))
    readonly property string nameString: pile.group && pile.group.name ? String(pile.group.name) : ""
    readonly property string iconSource: pile.group && typeof pile.group.icon === "string" ? pile.group.icon : ""
    readonly property bool iconShown: pile.iconSource !== "" && badge.status !== Image.Error
    readonly property bool urgent: !!pile.group && pile.group.urgent === true
    readonly property bool current: !!pile.group && pile.group.active === true

    // The windows a drag takes along: those on a desktop. Minimized ones stay
    // where they are.
    function movable() {
        var out = []
        var list = pile.group ? pile.group.windows : null
        if (!list) return out
        for (var i = 0; i < list.length; i++) {
            if (list[i] && list[i].minimized !== true) out.push(list[i])
        }
        return out
    }

    // ---- Measures -----------------------------------------------------------
    // The stack is at most this big; the front window keeps its own shape in it.
    readonly property int boxWidth: Math.round(150 * pile.unit)
    readonly property int boxHeight: Math.round(94 * pile.unit)
    readonly property real frontAspect: {
        var a = pile.frontRecord ? Number(pile.frontRecord.aspect) : 1.6
        if (!isFinite(a) || a <= 0) a = 1.6
        return Math.max(0.75, Math.min(2.4, a))
    }
    readonly property int frontWidth: Math.round(Math.min(pile.boxWidth, pile.boxHeight * pile.frontAspect))
    readonly property int frontHeight: Math.round(Math.min(pile.boxHeight, pile.boxWidth / pile.frontAspect))
    readonly property int markGap: Math.round(5 * pile.unit)
    readonly property int urgentSize: Math.round(7 * pile.unit)
    readonly property int currentSize: Math.round(6 * pile.unit)
    // What the dots after the name take from it.
    readonly property int urgentRoom: pile.urgent ? pile.urgentSize + pile.markGap : 0
    readonly property int currentRoom: pile.current ? pile.currentSize + pile.markGap : 0
    readonly property int marksRoom: pile.urgentRoom + pile.currentRoom
    // The name and the count stand beside the icon, under the stack.
    readonly property real labelLeft: pile.iconShown ? badge.x + badge.width + Math.round(8 * pile.unit) : stack.x
    readonly property real labelRoom: Math.max(0, pile.width - pile.labelLeft - Math.round(12 * pile.unit))

    implicitWidth: Math.round(236 * pile.unit)
    // 142 units, or what the two lines of text need where the type is larger.
    implicitHeight: Math.max(Math.round(142 * pile.unit), Math.ceil(countText.y + countText.height) + Math.round(3 * pile.unit))

    // A pile that goes away in the middle of its own drag lets the drag go.
    Component.onDestruction: if (pile.dragActive && pile.controller) pile.controller.endDrag(false)

    // ---- The plate: clear at rest, tinted under the pointer, lit when selected
    Rectangle {
        id: plate

        anchors.fill: parent
        radius: pile.plateCorner
        color: {
            if (!pile.look) return "transparent"
            if (pile.selected) return pile.look.tileActive
            if (pile.hovered) return pile.look.tileHover
            // The same tint without any strength, so the fade has no grey in it.
            return pile.look.alpha(pile.look.tileHover, 0)
        }
        border.width: 1
        border.color: {
            if (!pile.look) return "transparent"
            return pile.selected ? pile.look.panelRim : pile.look.alpha(pile.look.panelRim, 0)
        }

        Behavior on color { ColorAnimation { duration: pile.quick } }
        Behavior on border.color { ColorAnimation { duration: pile.quick } }

        FocusRing {
            shown: pile.selected
            strong: pile.railFocused
            radius: pile.plateCorner
        }
    }

    // ---- The pile -----------------------------------------------------------
    // Everything that steps back while the pile's windows are being dragged.
    Item {
        id: body

        anchors.fill: parent
        opacity: pile.lifted ? 0.45 : 1
        scale: area.pressed && !pile.lifted ? 0.985 : 1

        Behavior on opacity { NumberAnimation { duration: pile.swift; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: pile.quick; easing.type: Easing.OutCubic } }

        Item {
            id: stack

            x: Math.round(32 * pile.unit)
            y: Math.round(8 * pile.unit)
            width: pile.boxWidth
            height: pile.boxHeight

            // Turned about its left edge: the right side recedes.
            transform: Rotation {
                axis { x: 0; y: 1; z: 0 }
                origin.x: 0
                origin.y: stack.height / 2
                angle: pile.tilt
            }

            // Up to two more windows behind the front one: plain sheets, each
            // further left, smaller and fainter than the one before it.
            Rectangle {
                visible: pile.sheets >= 2
                x: front.x - Math.round(16 * pile.unit * pile.fan)
                y: front.y
                width: front.width
                height: front.height
                radius: pile.corner
                color: pile.look ? pile.look.card : "transparent"
                border.width: 1
                border.color: pile.look ? pile.look.cardRim : "transparent"
                transformOrigin: Item.Left
                scale: 0.86
                opacity: 0.55
                antialiasing: true
            }

            Rectangle {
                visible: pile.sheets >= 1
                x: front.x - Math.round(8 * pile.unit * pile.fan)
                y: front.y
                width: front.width
                height: front.height
                radius: pile.corner
                color: pile.look ? pile.look.card : "transparent"
                border.width: 1
                border.color: pile.look ? pile.look.cardRim : "transparent"
                transformOrigin: Item.Left
                scale: 0.93
                opacity: 0.8
                antialiasing: true
            }

            // A soft shadow under the front window.
            Rectangle {
                x: front.x
                y: front.y + Math.round(4 * pile.unit)
                width: front.width
                height: front.height
                radius: pile.corner
                color: pile.look ? pile.look.shadow : "transparent"
                antialiasing: true
            }

            // The app's most recent window, standing on the bottom left of the box.
            Item {
                id: front

                x: 0
                y: stack.height - front.height
                width: pile.frontWidth
                height: pile.frontHeight

                // One still preview, and only while GroupsView allows it; the
                // thumbnail draws the app icon on a card when there is none.
                WindowThumbnail {
                    anchors.fill: parent
                    controller: pile.controller
                    record: pile.frontRecord
                    capture: pile.capture && pile.frontRecord !== null
                    probe: false
                    live: false
                    radius: Math.round(9 * pile.unit)
                    iconSize: Math.round(42 * pile.unit)
                }

                // A hairline around it.
                Rectangle {
                    anchors.fill: parent
                    radius: pile.corner
                    color: "transparent"
                    border.width: 1
                    border.color: pile.look ? pile.look.cardRim : "transparent"
                    antialiasing: true
                }
            }
        }

        // The app's icon, a badge on the lower left corner of the stack. It is
        // not turned with the stack: the corner it sits on is the hinge.
        Image {
            id: badge

            x: Math.round(14 * pile.unit)
            y: stack.y + stack.height - Math.round(14 * pile.unit)
            width: Math.round(34 * pile.unit)
            height: badge.width
            visible: pile.iconShown
            source: pile.iconSource
            sourceSize.width: 128
            sourceSize.height: 128
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
        }

        Row {
            id: nameRow

            x: pile.labelLeft
            y: stack.y + stack.height + Math.round(4 * pile.unit)
            spacing: pile.markGap

            CFText {
                id: nameText

                width: Math.min(nameText.implicitWidth, Math.max(0, pile.labelRoom - pile.marksRoom))
                text: pile.nameString
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: Math.max(11, Math.round(13 * pile.unit))
                font.weight: Font.DemiBold
                color: pile.look ? pile.look.text : "transparent"
            }

            // A window of this app is asking for attention.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: pile.urgent
                width: pile.urgentSize
                height: pile.urgentSize
                radius: pile.urgentSize / 2
                color: pile.look ? pile.look.urgent : "transparent"
                antialiasing: true
            }

            // The app that has the focus.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: pile.current
                width: pile.currentSize
                height: pile.currentSize
                radius: pile.currentSize / 2
                color: pile.look ? pile.look.accent : "transparent"
                antialiasing: true
            }
        }

        CFText {
            id: countText

            x: pile.labelLeft
            y: nameRow.y + nameRow.height + Math.round(1 * pile.unit)
            width: pile.labelRoom
            text: pile.group && pile.controller ? pile.controller.windowsText(pile.total) : ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Math.max(10, Math.round(11.5 * pile.unit))
            color: pile.look ? pile.look.textDim : "transparent"
        }
    }

    // ---- Pointer ------------------------------------------------------------
    // Pointing only highlights: the stage does not change under a passing
    // pointer. A click selects the app, a double click brings it to the front,
    // a press that travels starts a drag of its windows towards a workspace tile.
    MouseArea {
        id: area

        anchors.fill: parent
        anchors.topMargin: -pile.reach
        anchors.bottomMargin: -pile.reach
        hoverEnabled: true
        preventStealing: true
        cursorShape: pile.lifted ? Qt.ClosedHandCursor : Qt.PointingHandCursor

        onPressed: function(mouse) {
            pile.pressX = mouse.x
            pile.pressY = mouse.y
            pile.pressMoved = false
            pile.dragActive = false
        }

        onPositionChanged: function(mouse) {
            if (!area.pressed || !pile.controller) return
            var p = area.mapToItem(null, mouse.x, mouse.y)
            if (pile.dragActive) {
                pile.controller.moveDrag(p.x, p.y)
                return
            }
            if (pile.pressMoved || !pile.group) return
            if (Math.abs(mouse.x - pile.pressX) + Math.abs(mouse.y - pile.pressY) <= Math.round(10 * pile.unit)) return
            // Too far to be a click, whether or not there is anything to drag.
            pile.pressMoved = true
            var list = pile.movable()
            if (list.length === 0) return
            pile.dragActive = pile.controller.beginDrag(list, pile.nameString, pile.iconSource, p.x, p.y) === true
        }

        onReleased: function(mouse) {
            if (!pile.dragActive) return
            pile.dragActive = false
            if (pile.controller) pile.controller.endDrag(true)
        }

        onCanceled: {
            var was = pile.dragActive
            pile.dragActive = false
            pile.pressMoved = false
            if (was && pile.controller) pile.controller.endDrag(false)
        }

        onClicked: function(mouse) {
            // The release that ends a drag is not a click.
            if (pile.pressMoved) {
                pile.pressMoved = false
                return
            }
            if (!pile.controller || !pile.group || pile.place < 0) return
            if (pile.controller.picking !== null || pile.controller.drag !== null) return
            pile.controller.selectRail(pile.place)
        }

        onDoubleClicked: function(mouse) {
            if (pile.pressMoved || !pile.controller || !pile.group) return
            if (pile.controller.picking !== null || pile.controller.drag !== null) return
            pile.controller.activateGroup(pile.group)
        }
    }
}
