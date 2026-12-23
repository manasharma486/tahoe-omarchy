// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the strip of desktops along the top of the overview.
// A frosted panel hugs a row of WorkspaceTile: the desktops of the overlay's
// monitor, the "+" tile for a new one, then the other monitors' behind a
// hairline. A tile lives as long as its workspace id is listed, so a new
// snapshot updates and moves tiles instead of rebuilding them. The strip
// measures, places and scrolls; what a tile does is the controller's business.
import QtQuick
import QtQuick.Effects
import Quickshell
import qs.components.glass
import "layout.js" as Layout

Item {
    id: strip

    required property var controller
    property real unit: 1

    readonly property var look: strip.controller.look
    readonly property var records: strip.controller.workspaces ? strip.controller.workspaces : []
    // Windows are being dragged, or a desktop is being chosen for some.
    readonly property bool placing: strip.controller.cargo !== null && strip.controller.cargo !== undefined

    // The snapshot as the strip shows it. `ids` is the model: a tile is kept
    // for as long as its id is listed. `slots` says, in the same order, what
    // each tile is, and `byKey` finds a slot from "w" + id. A hairline (seam)
    // goes before the first desktop of every monitor after the first; the "+"
    // tile belongs to the monitor before it.
    readonly property var plan: {
        var list = strip.records
        var ids = []
        var slots = []
        var byKey = {}
        var desks = 0
        var extras = 0
        var seams = 0
        var monitor = null
        for (var i = 0; i < list.length; i++) {
            var ws = list[i]
            if (!ws) continue
            var id = Number(ws.id)
            if (!isFinite(id) || id < 1 || id !== Math.floor(id)) continue
            var key = "w" + id
            if (byKey[key] !== undefined) continue
            var isNew = ws.isNew === true
            var seam = false
            if (!isNew) {
                var name = typeof ws.monitor === "string" ? ws.monitor : ""
                seam = monitor !== null && name !== monitor
                monitor = name
            }
            var entry = { id: id, record: ws, order: ids.length, fresh: isNew, seam: seam }
            byKey[key] = entry
            slots.push(entry)
            ids.push(id)
            if (isNew) extras++
            else desks++
            if (seam) seams++
        }
        return { ids: ids, slots: slots, byKey: byKey, desks: desks, extras: extras, seams: seams }
    }
    readonly property var ids: strip.plan.ids

    // ---- Measures ----------------------------------------------------------
    readonly property int gap: Math.round(10 * strip.unit)
    readonly property int pad: Math.round(10 * strip.unit)
    readonly property int corner: Math.round(24 * strip.unit)
    readonly property int freshWidth: Math.round(72 * strip.unit)
    // What a hairline adds before a tile: the line and its air.
    readonly property int seamWidth: 2 * Math.round(8 * strip.unit) + 1
    // The same three as in WorkspaceTile: they make the tile's height.
    readonly property int inner: Math.round(6 * strip.unit)
    readonly property int labelGap: Math.round(4 * strip.unit)
    readonly property int labelHeight: Math.round(20 * strip.unit)

    // One width for every desktop: as large as the strip allows.
    readonly property int tileWidth: {
        var low = Math.round(104 * strip.unit)
        var high = Math.round(184 * strip.unit)
        var p = strip.plan
        var extra = p.extras * (strip.freshWidth + strip.gap) + p.seams * strip.seamWidth + 2 * strip.pad
        var fit = Layout.fitTiles(p.desks, extra, strip.width, { min: low, max: high, gap: strip.gap })
        var w = fit ? Number(fit.width) : NaN
        return isFinite(w) ? Math.max(low, Math.min(high, Math.round(w))) : low
    }
    // The schematic box is 16:10 whatever the monitors are; each tile fits its
    // own monitor's shape into it, so all tiles are equally high.
    readonly property int tileHeight: 2 * strip.inner + Math.round((strip.tileWidth - 2 * strip.inner) / 1.6) + strip.labelGap + strip.labelHeight
    readonly property int rowWidth: {
        var p = strip.plan
        var n = p.ids.length
        if (n === 0) return 0
        return p.desks * strip.tileWidth + p.extras * strip.freshWidth + p.seams * strip.seamWidth + (n - 1) * strip.gap
    }
    readonly property int panelWidth: Math.max(0, Math.min(Math.floor(strip.width), strip.rowWidth + 2 * strip.pad))
    readonly property int panelHeight: strip.tileHeight + 2 * strip.pad
    // More desktops than fit: the row scrolls under the panel.
    readonly property int maxScroll: Math.max(0, strip.rowWidth + 2 * strip.pad - strip.panelWidth)
    readonly property bool overflow: strip.panelWidth > 0 && strip.maxScroll > 0

    // ---- Scrolling ---------------------------------------------------------
    property real scroll: 0
    // Whether the next change of `scroll` is seen moving.
    property bool glide: false
    // A tile is telling the controller where the pointer is (see
    // WorkspaceTile.pointing).
    property bool pointing: false
    // The pointer has the row (its wheel moved it, or it chose a desktop): the
    // row stays where it is until the keyboard selects a desktop again.
    property bool held: false

    // ---- Tiles arriving and finding a new place -----------------------------
    // The strip exists: a tile created from now on is a desktop that appeared.
    property bool ready: false
    // Set once the list of desktops really changed. Until then the tiles and
    // the panel are placed at once: the first layouts, while the surface gets
    // its size, must not be seen moving.
    property bool reflowed: false
    property string seenIds: ""

    implicitHeight: strip.panelHeight

    // The desktops of a snapshot, as one comparable string.
    function keyOf(list) {
        var out = []
        for (var i = 0; i < list.length; i++) {
            if (list[i]) out.push(String(list[i].id))
        }
        return out.join(",")
    }

    function slotWidth(at) {
        var entry = strip.plan.slots[at]
        if (!entry) return 0
        return (entry.seam ? strip.seamWidth : 0) + (entry.fresh ? strip.freshWidth : strip.tileWidth)
    }

    // Keeps the scroll position valid and, for a slot (`at` >= 0), scrolls just
    // enough to show it whole with room for its ring and a sliver of the next
    // tile, which says there is more.
    function reveal(at, smooth) {
        var limit = strip.maxScroll
        var next = Math.max(0, Math.min(limit, strip.scroll))
        if (limit > 0 && at >= 0 && at < strip.plan.slots.length) {
            var left = strip.pad
            for (var i = 0; i < at; i++) left += strip.slotWidth(i) + strip.gap
            var right = left + strip.slotWidth(at)
            var air = strip.pad + strip.gap + Math.round(18 * strip.unit)
            if (left - air < next) next = Math.max(0, left - air)
            else if (right + air > next + strip.panelWidth) next = Math.min(limit, right + air - strip.panelWidth)
        }
        next = Math.round(next)
        if (next === strip.scroll) return
        strip.glide = smooth === true
        strip.scroll = next
    }

    // Brings the selected desktop into view.
    function follow(smooth) {
        var entry = strip.plan.byKey["w" + strip.controller.stripKey]
        strip.reveal(entry ? entry.order : -1, smooth)
    }

    // The layout changed under the scroll position.
    function relayout() {
        if (strip.held) strip.reveal(-1, false)
        else strip.follow(false)
    }

    onPlanChanged: strip.relayout()
    onTileWidthChanged: strip.relayout()
    onMaxScrollChanged: strip.relayout()

    // A handler, not a binding: it runs before anything that follows from the
    // new snapshot, so what moves because of it already moves smoothly.
    onRecordsChanged: {
        var key = strip.keyOf(strip.records)
        if (strip.ready && strip.seenIds !== "" && key !== "" && key !== strip.seenIds) strip.reflowed = true
        strip.seenIds = key
    }

    Component.onCompleted: {
        strip.seenIds = strip.keyOf(strip.records)
        strip.ready = true
        strip.relayout()
    }

    Connections {
        target: strip.controller
        // Another desktop is selected: bring it into view. Not when the
        // pointer chose it: a pointer only chooses what it can already see,
        // and the row must not run away under it.
        function onStripKeyChanged() {
            if (strip.pointing) {
                strip.held = true
                return
            }
            strip.held = false
            strip.follow(true)
        }
    }

    Transition {
        id: slide

        NumberAnimation {
            properties: "x"
            duration: strip.look.move
            easing.type: Easing.BezierSpline
            easing.bezierCurve: strip.look.spatialCurve
        }
    }

    Item {
        id: panel

        // Still growing towards its new width (a desktop appeared): what lies
        // beyond its edge waits under it.
        readonly property bool growing: panel.width < strip.panelWidth - 0.5

        visible: strip.ids.length > 0
        x: Math.round((strip.width - panel.width) / 2)
        width: strip.panelWidth
        height: strip.panelHeight

        // In step with the tiles sliding inside it (the same time and curve).
        Behavior on width {
            enabled: strip.reflowed

            NumberAnimation {
                duration: strip.look.move
                easing.type: Easing.BezierSpline
                easing.bezierCurve: strip.look.spatialCurve
            }
        }

        BoxGlass {
            anchors.fill: parent
            radius: strip.corner
            color: strip.look.panel
        }

        // Under the tiles: a click between them is not a click on the desktop
        // behind, and the wheel moves the row when it does not all fit.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons

            onWheel: function(event) {
                if (!strip.overflow) {
                    event.accepted = false
                    return
                }
                var fine = event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0
                var delta = fine ? event.pixelDelta : event.angleDelta
                var along = Math.abs(delta.x) > Math.abs(delta.y) ? delta.x : delta.y
                var step = fine ? along : along / 120 * (strip.tileWidth + strip.gap)
                var next = Math.round(Math.max(0, Math.min(strip.maxScroll, strip.scroll - step)))
                event.accepted = true
                if (next === strip.scroll) return
                strip.held = true
                // A wheel notch glides; a touchpad already moves by itself.
                strip.glide = !fine
                strip.scroll = next
            }
        }

        // The shape the row is cut to when it scrolls: the panel's own.
        Rectangle {
            id: shape

            anchors.fill: parent
            radius: strip.corner
            visible: false
            layer.enabled: strip.overflow
        }

        // The tiles. Never interactive: the strip scrolls by itself (to the
        // selected desktop) or by the wheel, so a press is always a tile's.
        Flickable {
            id: scroller

            anchors.fill: parent
            contentWidth: strip.rowWidth + 2 * strip.pad
            contentHeight: scroller.height
            contentX: strip.scroll
            interactive: false
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            pixelAligned: true
            // Only when the tiles do not fit (or not yet, while the panel
            // grows): tiles out of view take no pointer, and when the row
            // scrolls they leave under the panel's rounded edge.
            clip: strip.overflow || panel.growing
            layer.enabled: strip.overflow
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: shape
            }

            Behavior on contentX {
                enabled: strip.glide

                NumberAnimation { duration: strip.look.swift; easing.type: Easing.OutCubic }
            }

            Row {
                id: row

                x: strip.pad
                y: strip.pad
                height: strip.tileHeight
                spacing: strip.gap
                move: strip.reflowed ? slide : null

                Repeater {
                    model: ScriptModel { values: strip.ids }

                    delegate: Item {
                        id: slot

                        required property var modelData

                        readonly property int key: {
                            var n = Number(slot.modelData)
                            return isFinite(n) ? n : 0
                        }
                        // What the plan says about this id; null once it left.
                        readonly property var entry: {
                            var found = strip.plan.byKey["w" + slot.key]
                            return found ? found : null
                        }
                        readonly property bool seam: slot.entry !== null && slot.entry.seam === true
                        readonly property bool fresh: slot.entry !== null && slot.entry.fresh === true
                        readonly property int lead: slot.seam ? strip.seamWidth : 0

                        width: slot.lead + (slot.fresh ? strip.freshWidth : strip.tileWidth)
                        height: strip.tileHeight
                        // The selected tile's ring and the grown target draw
                        // over the neighbours.
                        z: tile.lifted ? 1 : 0

                        // A desktop that appears later fades in once the others
                        // have made room; those the strip starts with arrive
                        // with the overview.
                        Component.onCompleted: {
                            if (strip.ready) appear.start()
                        }

                        SequentialAnimation {
                            id: appear

                            PropertyAction { target: slot; property: "opacity"; value: 0 }
                            PauseAnimation { duration: Math.round(strip.look.move * 0.6) }
                            NumberAnimation {
                                target: slot
                                property: "opacity"
                                to: 1
                                duration: strip.look.swift
                                easing.type: Easing.OutCubic
                            }
                        }

                        // The hairline, halfway between the two monitors' tiles.
                        Rectangle {
                            visible: slot.seam
                            x: Math.round((strip.seamWidth - strip.gap - 1) / 2)
                            y: Math.round(slot.height * 0.2)
                            width: 1
                            height: Math.round(slot.height * 0.6)
                            color: strip.look.panelRim
                        }

                        WorkspaceTile {
                            id: tile

                            controller: strip.controller
                            unit: strip.unit
                            workspace: slot.entry !== null ? slot.entry.record : null
                            workspaceId: slot.key
                            viewport: scroller
                            x: slot.lead
                            width: slot.width - slot.lead
                            height: slot.height

                            onPointingChanged: strip.pointing = tile.pointing
                        }
                    }
                }
            }
        }

        // The rim, in the accent colour while windows are being placed: the
        // strip is where they go.
        Rectangle {
            id: outline

            property color rim: strip.placing ? strip.look.alpha(strip.look.accent, 0.6) : strip.look.panelRim

            anchors.fill: parent
            radius: strip.corner
            color: "transparent"
            border.width: 1
            border.color: outline.rim
            antialiasing: true

            Behavior on rim { ColorAnimation { duration: strip.look.quick } }
        }

        // A glint just inside the top edge.
        Rectangle {
            x: strip.corner
            y: 1
            width: Math.max(0, panel.width - 2 * strip.corner)
            height: 1
            color: strip.look.panelGlint
        }
    }
}
