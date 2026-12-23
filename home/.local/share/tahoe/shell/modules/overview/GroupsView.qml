// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the windows by app, after Stage Manager. On the left a
// rail of piles (StagePile), one per app that has windows, most recently used
// first; on the right the stage: the selected app's windows as large cards
// (WindowGrid) under a header that says where they are and offers the one
// action that rearranges anything: collecting them on a desktop the user then
// chooses. Nothing moves by itself, and nothing here takes the keyboard.
import QtQuick
import Quickshell
import qs.components

Item {
    id: view

    required property var controller
    property real unit: 1

    // What lies in `direction` from the card at `index` on the stage, -1 at its
    // edge. OverviewWindow asks for every arrow key.
    function gridNeighbor(index, direction) {
        if (typeof stageGrid.gridNeighbor !== "function") return -1
        var next = stageGrid.gridNeighbor(index, direction)
        return typeof next === "number" ? next : -1
    }

    // ---- Look ---------------------------------------------------------------
    readonly property var look: view.controller ? view.controller.look : null
    readonly property int quick: view.look ? view.look.quick : 0
    readonly property int swift: view.look ? view.look.swift : 0
    readonly property int glideTime: view.look ? view.look.move : 0
    readonly property int pageTime: view.look ? view.look.page : 0
    readonly property var glideCurve: view.look ? view.look.spatialCurve : [0.38, 1.21, 0.22, 1, 1, 1]

    // ---- What the controller says ------------------------------------------
    readonly property var groups: {
        var list = view.controller ? view.controller.visibleGroups : null
        return list && typeof list.length === "number" ? list : []
    }
    // The rail's model is the keys alone: a pile stays the same item for as
    // long as its app is listed, and finds its record of the moment by key.
    readonly property var groupKeys: {
        var keys = []
        var list = view.groups
        for (var i = 0; i < list.length; i++) keys.push(list[i] ? String(list[i].key) : "")
        return keys
    }
    // "k" + key -> index in `groups`. A key is made from an app id, somebody
    // else's string: the prefix keeps it from naming a member of the map itself.
    readonly property var groupIndex: {
        var map = {}
        var list = view.groups
        for (var i = 0; i < list.length; i++) {
            if (list[i]) map["k" + list[i].key] = i
        }
        return map
    }
    readonly property int railIndex: {
        var at = view.controller ? Number(view.controller.railIndex) : -1
        return isFinite(at) ? Math.round(at) : -1
    }
    readonly property var stageGroup: {
        var g = view.controller ? view.controller.stageGroup : null
        return g ? g : null
    }
    // The stage arrives anew when another app takes it.
    readonly property string stageKey: view.stageGroup ? String(view.stageGroup.key) : ""
    readonly property string stageName: view.stageGroup && view.stageGroup.name ? String(view.stageGroup.name) : ""
    readonly property string stageIcon: view.stageGroup && typeof view.stageGroup.icon === "string" ? view.stageGroup.icon : ""
    // Where the app's windows are: the desktops of those that are not
    // minimized, each once, in the order of the windows; and how many those are.
    readonly property var stageWhere: {
        var places = []
        var seen = {}
        var shown = 0
        var list = view.stageGroup && view.stageGroup.windows ? view.stageGroup.windows : []
        var here = view.controller && view.controller.screenName ? String(view.controller.screenName) : ""
        for (var i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w || w.minimized === true) continue
            shown++
            var label = w.workspaceLabel !== undefined && w.workspaceLabel !== null ? String(w.workspaceLabel) : ""
            if (label === "") continue
            var monitor = w.monitor ? String(w.monitor) : ""
            var place = monitor !== "" && monitor !== here ? monitor + " · " + label : label
            if (seen["p" + place] === true) continue
            seen["p" + place] = true
            places.push(place)
        }
        return { places: places, shown: shown }
    }
    // The line under the app's name. Each sentence has one place marker, so a
    // monitor's name is never searched for another.
    readonly property string stageFacts: {
        var c = view.controller
        var g = view.stageGroup
        if (!c || !g) return ""
        var parts = [c.windowsText(typeof g.count === "number" ? g.count : 0)]
        var places = view.stageWhere.places
        if (places.length === 1) parts.push(c.tr("on Desktop %1").arg(places[0]))
        else if (places.length > 1) parts.push(c.tr("on Desktops %1").arg(places.join(", ")))
        if (typeof g.minimized === "number" && g.minimized > 0) parts.push(c.tr("%1 minimized").arg(g.minimized))
        return parts.join("  ·  ")
    }

    // ---- Previews -----------------------------------------------------------
    // What the controller allows in all, and the share of the piles: one still
    // preview for each of the first few. The stage gets the rest.
    readonly property int thumbnailBudget: {
        var n = view.controller ? Number(view.controller.maxThumbnails) : 0
        return isFinite(n) && n > 0 ? Math.floor(n) : 0
    }
    readonly property int pileBudget: Math.min(6, Math.floor(view.thumbnailBudget / 4))

    // ---- Measures -----------------------------------------------------------
    readonly property int railWidth: Math.round(236 * view.unit)
    readonly property int railGap: Math.round(26 * view.unit)
    readonly property int pileSpacing: Math.round(6 * view.unit)
    // One notch of the wheel: a pile and the space after it.
    readonly property int wheelStep: Math.round(142 * view.unit) + view.pileSpacing
    // How far the rail can be seen easing into place.
    readonly property int railReach: 2 * view.wheelStep
    // Room around the rail for the selection ring of a pile at its edge. The
    // ring has a fixed size, so this is not a multiple of the unit.
    readonly property int ringRoom: 10
    // Without apps there is no rail: the stage, with its empty state, takes it all.
    readonly property int stageLeft: view.groups.length > 0 ? view.railWidth + view.railGap : 0

    // ---- Moving the rail ----------------------------------------------------
    // The rail is always put where it belongs at once; `railShift` then draws
    // it as far back as it was moved and eases to zero, so the eye can follow.
    // (Animating the position itself would undo what positionViewAtIndex did.)
    property real railShift: 0
    // The rail has been put on the selected pile once: the first time is not
    // seen moving.
    property bool railPlaced: false

    function railLimit(y) {
        var low = rail.originY
        var high = Math.max(low, rail.originY + rail.contentHeight - rail.height)
        return Math.max(low, Math.min(high, y))
    }

    // The rail moved by `moved`: show it getting there. Nothing under Reduce Motion.
    function easeRail(moved) {
        settle.stop()
        if (view.quick <= 0) {
            view.railShift = 0
            return
        }
        view.railShift = Math.max(-view.railReach, Math.min(view.railReach, view.railShift + moved))
        settle.start()
    }

    // The wheel: `dy` further down the list, within what there is.
    function scrollRail(dy, eased) {
        var from = rail.contentY
        var to = view.railLimit(Math.round(from + dy))
        if (to === from) return
        rail.contentY = to
        if (eased) view.easeRail(to - from)
    }

    // Keeps the selected pile in view.
    function reveal() {
        var index = view.railIndex
        if (index < 0 || rail.height <= 0) return
        // The rows can be a snapshot behind the selection: catch up first.
        rail.forceLayout()
        if (index >= rail.count) return
        var from = rail.contentY
        rail.positionViewAtIndex(index, ListView.Contain)
        var moved = rail.contentY - from
        var first = !view.railPlaced
        view.railPlaced = true
        if (moved !== 0 && !first) view.easeRail(moved)
    }

    onRailIndexChanged: Qt.callLater(view.reveal)

    NumberAnimation {
        id: settle

        target: view
        property: "railShift"
        to: 0
        duration: view.quick
        easing.type: Easing.OutCubic
    }

    // ---- The stage arriving -------------------------------------------------
    // Another app takes the stage: a short fade and a slide from the left. Not
    // for the first one, which arrives with the whole view.
    property bool settled: false

    function arrive() {
        arrival.stop()
        if (!view.settled || view.pageTime <= 0 || view.stageKey === "") {
            // Never left half way: this is where the animation ends.
            stage.opacity = 1
            stage.offset = 0
            return
        }
        arrival.start()
    }

    onStageKeyChanged: view.arrive()

    ParallelAnimation {
        id: arrival

        NumberAnimation {
            target: stage
            property: "opacity"
            from: 0
            to: 1
            duration: view.pageTime
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: stage
            property: "offset"
            from: -Math.round(12 * view.unit)
            to: 0
            duration: view.pageTime
            easing.type: Easing.BezierSpline
            easing.bezierCurve: view.glideCurve
        }
    }

    Component.onCompleted: {
        view.settled = true
        Qt.callLater(view.reveal)
    }

    // ---- The rail -----------------------------------------------------------
    Item {
        id: railBox

        width: view.railWidth
        height: view.height
        visible: view.groups.length > 0

        // The wheel moves the rail. Under the piles, and it takes no button: a
        // click on the empty part of the rail still reaches the backdrop.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton

            onWheel: function(wheel) {
                // A touchpad gives pixels and moves by itself; a wheel gives
                // notches, one pile each, and the rail eases after them.
                if (wheel.pixelDelta.y !== 0) view.scrollRail(-wheel.pixelDelta.y, false)
                else if (wheel.angleDelta.y !== 0) view.scrollRail(-wheel.angleDelta.y / 120 * view.wheelStep, true)
            }
        }

        // The piles are cut off a little outside the rail rather than at its
        // edge, so the selection ring of a pile at the edge shows whole.
        Item {
            id: railClip

            x: -view.ringRoom
            y: -view.ringRoom
            width: railBox.width + 2 * view.ringRoom
            height: railBox.height + 2 * view.ringRoom
            clip: true

            ListView {
                id: rail

                x: view.ringRoom
                y: view.ringRoom
                width: railBox.width
                height: railBox.height
                // Drawn as far back as it was just moved (see railShift). A
                // transform, so the list itself is not laid out again for it.
                transform: Translate { y: Math.round(view.railShift) }
                // Never interactive: the rail moves by the wheel and to the
                // selected pile, so a press is always a pile's.
                interactive: false
                keyNavigationEnabled: false
                currentIndex: -1
                highlightFollowsCurrentItem: false
                spacing: view.pileSpacing
                cacheBuffer: view.wheelStep
                // The piles just outside stay drawn: the rail eases over them.
                displayMarginBeginning: view.railReach + view.ringRoom
                displayMarginEnd: view.railReach + view.ringRoom
                model: ScriptModel { values: view.groupKeys }

                onHeightChanged: Qt.callLater(view.reveal)

                delegate: StagePile {
                    id: entry

                    required property var modelData

                    // Where this app is among the groups now: read from the
                    // map, which is never behind the snapshot as a row can be.
                    readonly property int at: {
                        var found = view.groupIndex["k" + entry.modelData]
                        return typeof found === "number" ? found : -1
                    }
                    // On screen: in the rail, counting the room for the ring
                    // and the stretch the rail is easing over.
                    readonly property bool inView: entry.y + entry.height > rail.contentY - view.ringRoom - Math.max(0, view.railShift)
                                                   && entry.y < rail.contentY + rail.height + view.ringRoom - Math.min(0, view.railShift)

                    width: rail.width
                    // The selected pile's ring draws over its neighbours.
                    z: entry.selected ? 2 : 1
                    controller: view.controller
                    unit: view.unit
                    group: entry.at >= 0 && entry.at < view.groups.length ? view.groups[entry.at] : null
                    place: entry.at
                    selected: entry.at >= 0 && entry.at === view.railIndex
                    reach: view.pileSpacing / 2
                    // One still preview for each of the first piles while it is
                    // on screen. Not for the selected app: its windows are on
                    // the stage, and no window is captured twice.
                    capture: entry.at >= 0 && entry.at < view.pileBudget && !entry.selected && entry.inView
                }

                // Apps coming and going: a new pile fades in and the others
                // close ranks with a glide. A transition cut short by the next
                // change must not leave a pile faint, hence the second animation.
                add: Transition {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: view.swift; easing.type: Easing.OutCubic }
                }
                move: Transition {
                    NumberAnimation { property: "y"; duration: view.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: view.glideCurve }
                    NumberAnimation { property: "opacity"; to: 1; duration: view.swift; easing.type: Easing.OutCubic }
                }
                displaced: Transition {
                    NumberAnimation { property: "y"; duration: view.glideTime; easing.type: Easing.BezierSpline; easing.bezierCurve: view.glideCurve }
                    NumberAnimation { property: "opacity"; to: 1; duration: view.swift; easing.type: Easing.OutCubic }
                }
            }
        }

        // More apps than fit: where the rail is among them, as in the grid.
        // Takes no input.
        Rectangle {
            id: thumb

            readonly property real share: rail.visibleArea.heightRatio
            readonly property int span: Math.max(Math.round(28 * view.unit), Math.round(railBox.height * Math.min(1, thumb.share)))

            visible: thumb.share > 0 && thumb.share < 0.999 && railBox.height > thumb.span
            x: railBox.width - thumb.width - Math.round(3 * view.unit)
            y: Math.max(0, Math.min(railBox.height - thumb.span, Math.round(rail.visibleArea.yPosition * railBox.height)))
            width: Math.max(3, Math.round(3 * view.unit))
            height: thumb.span
            radius: thumb.width / 2
            color: view.look ? view.look.textFaint : "transparent"
        }
    }

    // ---- The stage ----------------------------------------------------------
    Item {
        id: stage

        // How far from its place the stage is while it arrives.
        property real offset: 0

        x: view.stageLeft + stage.offset
        width: Math.max(0, view.width - view.stageLeft)
        height: view.height

        // Which app this is, where its windows are, and the one action.
        Item {
            id: header

            readonly property bool iconShown: view.stageIcon !== "" && appIcon.status !== Image.Error
            // In line with the cards: WindowGrid keeps this much room around them.
            readonly property int inset: Math.round(12 * view.unit)

            width: stage.width
            height: Math.round(60 * view.unit)
            visible: view.stageGroup !== null

            Image {
                id: appIcon

                x: header.inset
                y: Math.round((header.height - appIcon.height) / 2)
                width: Math.round(44 * view.unit)
                height: appIcon.width
                visible: header.iconShown
                source: view.stageIcon
                sourceSize.width: 128
                sourceSize.height: 128
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
            }

            Column {
                id: words

                x: header.iconShown ? appIcon.x + appIcon.width + Math.round(12 * view.unit) : header.inset
                y: Math.round((header.height - words.height) / 2)
                width: Math.max(0, collect.x - Math.round(18 * view.unit) - words.x)
                spacing: Math.round(1 * view.unit)

                CFText {
                    width: words.width
                    text: view.stageName
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: Math.max(14, Math.round(20 * view.unit))
                    font.weight: Font.DemiBold
                    color: view.look ? view.look.text : "transparent"
                }

                CFText {
                    width: words.width
                    visible: view.stageFacts !== ""
                    text: view.stageFacts
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: Math.max(10, Math.round(12.5 * view.unit))
                    color: view.look ? view.look.textDim : "transparent"
                }
            }

            // The explicit action: choose a desktop for this app's windows.
            // The same as Ctrl+Return on a pile, or dragging the pile onto a
            // workspace tile. Minimized windows stay where they are, so with
            // nothing but those there is nothing to collect.
            PillButton {
                id: collect

                x: header.width - collect.width - header.inset
                y: Math.round((header.height - collect.height) / 2)
                look: view.look
                unit: view.unit
                primary: true
                glyph: "stack"
                text: view.controller ? view.controller.tr("Collect on a Desktop…") : ""
                enabled: view.stageWhere.shown > 0
                onClicked: {
                    if (view.controller) view.controller.beginPick("group")
                }
            }
        }

        WindowGrid {
            id: stageGrid

            y: view.stageGroup !== null ? header.height + Math.round(10 * view.unit) : 0
            width: stage.width
            height: Math.max(0, stage.height - stageGrid.y)
            controller: view.controller
            unit: view.unit
            items: view.controller.stageWindows
            pool: view.controller.stageWindows
            selectedIndex: view.controller.gridIndex
            focused: view.controller.zone === "grid"
            spotlight: 0
            showDesktop: true
            thumbnailLimit: Math.max(0, view.thumbnailBudget - view.pileBudget)
            emptyTitle: view.controller.filtering ? view.controller.tr("No apps match") : view.controller.tr("No open windows")
            emptyHint: view.controller.filtering ? view.controller.tr("Press Esc to clear the filter") : ""
        }
    }
}
