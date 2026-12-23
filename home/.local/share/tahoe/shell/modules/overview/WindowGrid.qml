// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the windows as large preview cards in a justified grid
// (layout.js): rows of one height in which every window keeps its own shape.
// One card per window of `pool`, kept by address: a card that is filtered out
// and comes back, or finds a new place, is the same card, so it glides or fades
// and its preview is not taken again. The grid places the cards, keeps the
// budget of previews and scrolls when they do not fit; it decides nothing.
import QtQuick
import Quickshell
import qs.components
import "layout.js" as Layout

Item {
    id: grid

    required property var controller
    // The layout unit: 1.0 on a 1600x900 screen.
    property real unit: 1
    // The windows shown, in order (window records of model.js).
    property var items: []
    // Every window a card is kept for; `items` is a part of it.
    property var pool: grid.items
    // The index in `items` of the selected card; -1 for none.
    property int selectedIndex: -1
    // The keyboard is on the cards.
    property bool focused: false
    // The workspace whose windows stand out; 0 for none.
    property int spotlight: 0
    // Say on each card which desktop its window is on.
    property bool showDesktop: true
    // Previews alive at once; the cards beyond that show their icon.
    property int thumbnailLimit: grid.controller ? grid.controller.maxThumbnails : 0
    // What to say when there are no cards.
    property string emptyTitle: ""
    property string emptyHint: ""

    // The geometry of the cards, from Layout.grid():
    // { cells, rows, rowHeight, contentHeight, overflow }.
    readonly property var layout: grid.arrangement.layout

    // The index an arrow key ("left", "right", "up", "down") reaches from the
    // card at `index`; -1 where the grid ends.
    function neighbor(index, direction) {
        return Layout.neighbor(grid.layout, index, direction)
    }

    // The same, under the name the overlay asks its view for.
    function gridNeighbor(index, direction) {
        return grid.neighbor(index, direction)
    }

    // Scrolls just far enough to show the card at `index` completely.
    function reveal(index) {
        var cells = grid.layout.cells
        if (!grid.overflowing || typeof index !== "number" || index < 0 || index >= cells.length) return
        var c = cells[index]
        if (!c) return
        // Cells are counted from the area; what scrolls starts `pad` above it.
        grid.scrollTo(Layout.scrollFor({ y: c.y + grid.pad, height: c.height }, grid.scrollGoal,
                                       grid.height, grid.contentExtent, Math.round(14 * grid.unit)))
    }

    // ---- The cards and their places ----------------------------------------
    readonly property var look: grid.controller ? grid.controller.look : null
    readonly property var entries: grid.items && typeof grid.items.length === "number" ? grid.items : []
    readonly property int count: grid.entries.length

    // What the cards are laid out for: the room (the grid without `pad` on
    // every side) and the unit of that moment. Kept by resize(), see there.
    property var frame: ({ width: 0, height: 0, unit: 1, pad: 0 })
    // Room around the cards for the selection ring, the shadows and the lift.
    readonly property int pad: grid.frame.pad
    // The cards have their places: from now on a change of place glides.
    property bool settled: false

    // One card per window: the addresses, sorted so that a window changing its
    // place in the list moves nothing in the model, and the record of each.
    readonly property var roster: {
        var records = {}
        var addresses = []
        var lists = [grid.pool, grid.entries]
        for (var l = 0; l < lists.length; l++) {
            var list = lists[l]
            if (!list || typeof list.length !== "number") continue
            for (var i = 0; i < list.length; i++) {
                var address = list[i] ? list[i].address : null
                if (typeof address !== "string" || address === "") continue
                if (records["a" + address] === undefined) addresses.push(address)
                records["a" + address] = list[i]
            }
        }
        addresses.sort()
        return { addresses: addresses, records: records }
    }

    // The record a card shows: the controller's newest, else the one this grid
    // was given (which is still there in the moment a snapshot is replaced).
    function recordOf(address) {
        var known = grid.controller ? grid.controller.byAddress : null
        var record = known ? known[address] : null
        if (!record) record = grid.roster.records["a" + address]
        return record ? record : null
    }

    // One consistent picture of where everything is: the layout, and for each
    // window shown its index and its cell. The cards read only this, so none
    // of them ever sees a new index next to an old cell.
    readonly property var arrangement: {
        var list = grid.entries
        var f = grid.frame
        var aspects = []
        var i
        for (i = 0; i < list.length; i++) aspects.push(list[i] ? Number(list[i].aspect) : 1.6)
        var result = Layout.grid(aspects, f.width, f.height, {
            gap: Math.round(22 * f.unit),
            rowGap: Math.round(16 * f.unit),
            caption: Math.round(40 * f.unit),
            minRowHeight: Math.round(108 * f.unit),
            maxRowHeight: Math.min(Math.round(460 * f.unit), Math.round(0.62 * f.height)),
            top: false
        })
        var cells = result.cells
        var places = {}
        for (i = 0; i < list.length && i < cells.length; i++) {
            var address = list[i] ? list[i].address : null
            if (typeof address !== "string" || address === "" || places["a" + address] !== undefined) continue
            places["a" + address] = { index: i, cell: cells[i] }
        }
        return { layout: result, places: places, entries: list }
    }

    // ---- Previews: who may hold one ----------------------------------------
    // Counted for the scroll position in steps, not on every frame of a scroll.
    readonly property int budgetStep: Math.max(1, Math.round(24 * grid.unit))
    readonly property real budgetY: Math.round(flick.contentY / grid.budgetStep) * grid.budgetStep

    // By window: its rank in the budget (the cards on screen, at most
    // thumbnailLimit of them), and whether it is one of the two that may try a
    // preview while it is not known yet that previews work. Those two are
    // windows on a desktop when there are any: a minimized window is the
    // likeliest to give nothing, and should not be what decides.
    readonly property var budget: {
        var plan = grid.arrangement
        var list = plan.entries
        var cells = plan.layout.cells
        var given = Layout.budget(cells, grid.budgetY - grid.pad, grid.height, grid.thumbnailLimit, grid.selectedIndex)
        var ranks = {}
        var probes = {}
        var open = []
        var away = []
        var i
        for (i = 0; i < list.length && i < given.length; i++) {
            if (!list[i] || typeof list[i].address !== "string" || !(given[i] >= 0)) continue
            ranks["a" + list[i].address] = given[i]
            if (list[i].minimized === true) away.push("a" + list[i].address)
            else open.push("a" + list[i].address)
        }
        var order = open.concat(away)
        for (i = 0; i < order.length && i < 2; i++) probes[order[i]] = true
        return { ranks: ranks, probes: probes }
    }

    // ---- Scrolling ---------------------------------------------------------
    readonly property bool overflowing: grid.layout.overflow === true
    // The height of what scrolls: the rows and the room around them.
    readonly property real contentExtent: grid.overflowing ? Math.max(grid.height, grid.layout.contentHeight + 2 * grid.pad) : grid.height
    readonly property real maxScroll: Math.max(0, grid.contentExtent - grid.height)
    // Where the view is going; the Flickable follows.
    property real scrollGoal: 0
    // A touchpad is being followed: no glide.
    property bool tracking: false

    function scrollTo(y) {
        var n = Number(y)
        grid.scrollGoal = Math.round(Math.max(0, Math.min(grid.maxScroll, isFinite(n) ? n : 0)))
    }

    onMaxScrollChanged: grid.scrollTo(grid.scrollGoal)

    // Some of the card at `index` is on screen, where the view is going.
    function inView(index) {
        var cells = grid.layout.cells
        if (typeof index !== "number" || index < 0 || index >= cells.length || !cells[index]) return false
        var top = cells[index].y + grid.pad - grid.scrollGoal
        return top + cells[index].height > 0 && top < grid.height
    }

    // Keeps the selected card in view when the selection moved or the cards
    // did. Not while the pointer is in charge and the card shows at all: then
    // the pointer chose it where it is, and scrolling it whole into view would
    // only put the next card under the pointer, and so on down the grid.
    function follow() {
        var index = grid.selectedIndex
        if (grid.controller && grid.controller.pointerArmed === true && grid.inView(index)) return
        grid.reveal(index)
    }

    // Where the selected card is, top to bottom: a change is worth following,
    // a new snapshot that moves nothing is not.
    readonly property string selectedSpan: {
        var cells = grid.layout.cells
        var c = grid.selectedIndex >= 0 && grid.selectedIndex < cells.length ? cells[grid.selectedIndex] : null
        return c ? c.y + ":" + c.height : ""
    }

    // A view switch can destroy this grid before a queued callback runs.
    Timer { id: followTimer; interval: 0; onTriggered: grid.follow() }
    onSelectedIndexChanged: followTimer.restart()
    onSelectedSpanChanged: followTimer.restart()

    // ---- Size --------------------------------------------------------------
    // The surface gets its size a moment after it was created, and a monitor
    // can change its mode. A new size is not a move: the glide is turned off
    // first, then the frame changes, in one step, and every card takes its
    // place at once. The glide comes back when the size has stopped changing.
    function resize() {
        var u = grid.unit > 0 ? grid.unit : 1
        var pad = Math.round(12 * u)
        var w = Math.max(0, Math.floor(grid.width - 2 * pad))
        var h = Math.max(0, Math.floor(grid.height - 2 * pad))
        var f = grid.frame
        if (f.width === w && f.height === h && f.unit === u) return
        grid.settled = false
        grid.frame = { width: w, height: h, unit: u, pad: pad }
        grid.reveal(grid.selectedIndex)
        Qt.callLater(grid.settle)
    }

    function settle() {
        if (grid.frame.width > 0 && grid.frame.height > 0) grid.settled = true
    }

    onWidthChanged: grid.resize()
    onHeightChanged: grid.resize()
    onUnitChanged: grid.resize()
    Component.onCompleted: grid.resize()

    // The wheel scrolls the cards when they do not fit. Behind the cards, and
    // taking no button: a click on empty space still reaches the backdrop.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton

        onWheel: function(event) {
            if (!grid.overflowing) {
                event.accepted = false
                return
            }
            // A touchpad says how far and is followed directly; a wheel says
            // how many steps, and each step glides.
            var fine = event.pixelDelta.y !== 0
            var dy = fine ? event.pixelDelta.y : event.angleDelta.y / 120 * Math.round(72 * grid.unit)
            if (dy === 0) return
            grid.tracking = fine
            grid.scrollTo(grid.scrollGoal - dy)
            grid.tracking = false
        }
    }

    // Not interactive: it never takes a press, so a card keeps its drag and
    // empty space stays click-through. It only holds the cards and clips them
    // when they scroll.
    Flickable {
        id: flick

        anchors.fill: parent
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        pixelAligned: true
        contentWidth: flick.width
        contentHeight: grid.contentExtent
        contentY: grid.scrollGoal
        // Also while it is still on its way back after the cards fit again.
        clip: grid.overflowing || flick.contentY > 0.5

        Behavior on contentY {
            enabled: grid.settled && !grid.tracking
            NumberAnimation { duration: grid.look ? grid.look.quick : 0; easing.type: Easing.OutCubic }
        }

        Repeater {
            model: ScriptModel { values: grid.roster.addresses }

            delegate: WindowCard {
                id: entry

                required property var modelData

                readonly property string key: "a" + entry.modelData
                // { index, cell } while the window is among those shown.
                readonly property var spot: {
                    var found = grid.arrangement.places[entry.key]
                    return found ? found : null
                }

                controller: grid.controller
                unit: grid.unit
                record: grid.recordOf(String(entry.modelData))
                place: entry.spot ? entry.spot.index : -1
                cell: entry.spot ? entry.spot.cell : null
                originX: grid.pad
                originY: grid.pad
                selected: entry.spot !== null && entry.spot.index === grid.selectedIndex
                gridFocused: grid.focused
                spotlight: grid.spotlight
                showDesktop: grid.showDesktop
                capture: grid.budget.ranks[entry.key] >= 0
                probe: grid.budget.probes[entry.key] === true
                animated: grid.settled
                // The card pointed at and the selected one are not drawn over.
                z: entry.hovered ? 2 : (entry.selected ? 1 : 0)
            }
        }
    }

    // There is more than fits: where the view is in it. Takes no input.
    Rectangle {
        id: thumb

        readonly property real track: Math.max(0, grid.height - 2 * grid.pad)
        readonly property real progress: grid.maxScroll > 0 ? Math.max(0, Math.min(1, flick.contentY / grid.maxScroll)) : 0

        visible: grid.overflowing && grid.maxScroll > 0
        x: grid.width - thumb.width
        y: grid.pad + Math.max(0, thumb.track - thumb.height) * thumb.progress
        width: Math.max(3, Math.round(3 * grid.unit))
        height: Math.max(Math.round(28 * grid.unit), grid.contentExtent > 0 ? thumb.track * Math.min(1, grid.height / grid.contentExtent) : 0)
        radius: thumb.width / 2
        color: grid.look ? grid.look.textFaint : "transparent"
    }

    // No windows, or none that match. Takes no input either: a click here is a
    // click on the backdrop.
    Column {
        id: blank

        anchors.centerIn: parent
        spacing: Math.round(6 * grid.unit)
        opacity: grid.count === 0 ? 1 : 0
        visible: blank.opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: grid.look ? grid.look.swift : 0; easing.type: Easing.OutCubic } }

        Glyph {
            anchors.horizontalCenter: parent.horizontalCenter
            kind: "grid"
            size: Math.round(34 * grid.unit)
            color: grid.look ? grid.look.textFaint : "transparent"
        }

        Item {
            width: 1
            height: Math.round(6 * grid.unit)
        }

        CFText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, Math.max(0, grid.width - 2 * grid.pad))
            visible: grid.emptyTitle !== ""
            text: grid.emptyTitle
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Math.max(13, Math.round(17 * grid.unit))
            font.weight: Font.DemiBold
            color: grid.look ? grid.look.text : "transparent"
        }

        CFText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, Math.max(0, grid.width - 2 * grid.pad))
            visible: grid.emptyHint !== ""
            text: grid.emptyHint
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Math.max(11, Math.round(13 * grid.unit))
            color: grid.look ? grid.look.textDim : "transparent"
        }
    }
}
