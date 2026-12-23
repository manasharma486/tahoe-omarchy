// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: one desktop of the workspace strip. It shows a
// schematic of the workspace (its windows as rectangles placed from Hyprland's
// numbers: a drawing, nothing is captured), its name and its window count. For
// the record marked isNew it is the "+" tile that stands for a new desktop.
// The tile reports the pointer and whether dragged windows are over it; what a
// click or a drop does is decided by the controller.
import QtQuick
import qs.components

Item {
    id: tile

    required property var controller
    property real unit: 1
    // The workspace record (model.js). Null for the moment in which a snapshot
    // is being replaced: every binding below copes with that.
    property var workspace: null
    // The id this tile stands for. Unlike the record it is never missing.
    property int workspaceId: 0
    // The item the tile is seen through, when the strip scrolls: dragged
    // windows outside it are not over this tile, even where the tile extends.
    property Item viewport: null
    // True while this tile tells the controller where the pointer is. What
    // changes meanwhile (the chosen desktop, while one is being chosen) was
    // the pointer's doing, not the keyboard's: the strip does not scroll then.
    property bool pointing: false

    readonly property var look: tile.controller.look
    readonly property var ws: tile.workspace ? tile.workspace : null

    // ---- What the record says ---------------------------------------------
    readonly property bool fresh: tile.ws !== null && tile.ws.isNew === true
    readonly property bool current: tile.ws !== null && tile.ws.focused === true
    readonly property bool onScreen: tile.ws !== null && tile.ws.active === true
    readonly property bool urgent: tile.ws !== null && tile.ws.urgent === true
    readonly property int count: {
        var n = tile.ws !== null ? Number(tile.ws.windows) : 0
        return isFinite(n) && n > 0 ? Math.round(n) : 0
    }
    // On another monitor than the overlay's: named after that monitor.
    readonly property bool foreign: tile.ws !== null && tile.ws.primary !== true
        && typeof tile.ws.monitor === "string" && tile.ws.monitor !== ""
    readonly property string shortName: tile.ws !== null && tile.ws.label !== undefined && tile.ws.label !== null
        ? String(tile.ws.label) : ""
    readonly property string fullName: {
        if (tile.ws === null) return ""
        if (tile.foreign) return tile.ws.monitor + " \u00b7 " + tile.shortName
        return tile.controller.tr("Desktop %1").arg(tile.shortName)
    }
    readonly property var panes: {
        var m = tile.ws !== null && !tile.fresh ? tile.ws.minimap : null
        return m && m.length > 0 ? m : []
    }

    // ---- What the overview is doing ---------------------------------------
    readonly property bool hovered: area.containsMouse
    // The selected desktop of the strip (controller.stripIndex is where
    // controller.stripKey is found; the key is this tile's id).
    readonly property bool selected: tile.ws !== null && tile.controller.stripKey === tile.workspaceId
        && (tile.controller.zone === "strip" || tile.controller.picking !== null)
    // Windows are being placed (dragged, or a desktop is being chosen for
    // them), and this desktop would take them.
    readonly property bool placing: tile.controller.cargo !== null && tile.controller.cargo !== undefined
    readonly property bool accepting: tile.placing && tile.ws !== null && tile.controller.canDrop(tile.ws) === true
    // The dragged windows are over this tile. It reads the drag position, so
    // it follows the pointer; the tile counts a little beyond its own edge.
    readonly property bool dropHover: {
        var c = tile.controller
        if (c.drag === null || tile.ws === null || c.canDrop(tile.ws) !== true) return false
        var seen = tile.viewport
        if (seen) {
            var v = seen.mapFromItem(null, c.dragX, c.dragY)
            if (v.x < 0 || v.y < 0 || v.x > seen.width || v.y > seen.height) return false
        }
        var p = tile.mapFromItem(null, c.dragX, c.dragY)
        var reach = Math.round(6 * tile.unit)
        return p.x >= -reach && p.y >= -reach && p.x <= tile.width + reach && p.y <= tile.height + reach
    }
    // This is where the windows would go: under the drag, or the chosen tile.
    readonly property bool aimed: {
        if (!tile.accepting) return false
        if (tile.controller.drag !== null) return tile.controller.dropTarget === tile.workspaceId
        return tile.controller.picking !== null && tile.controller.stripKey === tile.workspaceId
    }
    readonly property bool usable: tile.placing ? tile.accepting : (!tile.fresh || tile.controller.canCreate === true)
    // Drawn above its neighbours (the strip raises the tile's slot).
    readonly property bool lifted: tile.aimed || tile.selected

    // ---- Measures. WorkspaceStrip computes the tile height from the first
    // three, so they have to stay in step with it. ---------------------------
    readonly property int inner: Math.round(6 * tile.unit)
    readonly property int labelGap: Math.round(4 * tile.unit)
    readonly property int labelHeight: Math.round(20 * tile.unit)
    readonly property int corner: Math.round(14 * tile.unit)
    readonly property int hair: Math.max(1, Math.round(tile.unit))
    // Never below what stays readable on a small screen.
    readonly property int nameSize: Math.max(11, Math.round(12 * tile.unit))
    readonly property int smallSize: Math.max(10, Math.round(11 * tile.unit))

    function fraction(value) {
        var n = Number(value)
        if (!isFinite(n)) return 0
        return Math.max(0, Math.min(1, n))
    }

    scale: tile.aimed ? 1.04 : 1
    transformOrigin: Item.Center

    Behavior on scale { NumberAnimation { duration: tile.look.quick; easing.type: Easing.OutCubic } }

    onDropHoverChanged: tile.controller.setDropTarget(tile.workspaceId, tile.dropHover)

    Component.onDestruction: {
        if (!tile.controller) return
        tile.controller.setDropTarget(tile.workspaceId, false)
        if (tile.workspaceId !== 0 && tile.controller.hoverWorkspace === tile.workspaceId) tile.controller.hoverStrip(0, 0, 0)
    }

    // Two tiles can both count the pointer as theirs where their reaches meet.
    // When the other one lets go, this one says again that it is under it.
    Connections {
        target: tile.controller
        function onDropTargetChanged() {
            if (tile.dropHover && tile.controller.dropTarget === 0) tile.controller.setDropTarget(tile.workspaceId, true)
        }
    }

    // Everything that dims when the tile cannot be used. The selection ring is
    // outside it, so it stays clear on a dimmed tile.
    Item {
        id: body

        anchors.fill: parent
        opacity: tile.usable ? 1 : (tile.fresh ? 0.45 : 0.4)

        Behavior on opacity { NumberAnimation { duration: tile.look.quick; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: tile.corner
            color: tile.aimed ? tile.look.accentSoft
                 : tile.onScreen ? tile.look.tileActive
                 : tile.hovered ? tile.look.tileHover
                 : tile.look.tile

            Behavior on color { ColorAnimation { duration: tile.look.quick } }
        }

        // The schematic box: the same height for every tile of the strip.
        Item {
            id: box

            x: tile.inner
            y: tile.inner
            width: Math.max(0, tile.width - 2 * tile.inner)
            height: Math.max(0, tile.height - 2 * tile.inner - tile.labelGap - tile.labelHeight)

            // The monitor, in its own shape, fitted into the box.
            Rectangle {
                id: well

                readonly property real ratio: {
                    var a = tile.ws !== null ? Number(tile.ws.aspect) : 1.6
                    return isFinite(a) && a > 0 ? a : 1.6
                }
                // The box is wider than the monitor's shape: its height decides.
                readonly property bool tall: box.height > 0 && box.width / box.height > well.ratio
                readonly property int margin: Math.round(2 * tile.unit)
                readonly property int innerWidth: Math.max(0, well.width - 2 * well.margin)
                readonly property int innerHeight: Math.max(0, well.height - 2 * well.margin)

                visible: !tile.fresh
                width: well.tall ? Math.round(box.height * well.ratio) : box.width
                height: well.tall ? box.height : Math.min(box.height, Math.round(box.width / well.ratio))
                x: Math.round((box.width - well.width) / 2)
                y: Math.round((box.height - well.height) / 2)
                radius: Math.round(8 * tile.unit)
                color: tile.look.well

                // One rectangle per window, where Hyprland says the window is.
                Repeater {
                    model: tile.panes

                    delegate: Rectangle {
                        id: pane

                        required property var modelData

                        readonly property var entry: pane.modelData ? pane.modelData : null
                        readonly property bool front: pane.entry !== null && pane.entry.active === true
                        readonly property int x0: well.margin + Math.round(tile.fraction(pane.entry !== null ? pane.entry.x : 0) * well.innerWidth)
                        readonly property int x1: well.margin + Math.round(tile.fraction(pane.entry !== null ? Number(pane.entry.x) + Number(pane.entry.width) : 0) * well.innerWidth)
                        readonly property int y0: well.margin + Math.round(tile.fraction(pane.entry !== null ? pane.entry.y : 0) * well.innerHeight)
                        readonly property int y1: well.margin + Math.round(tile.fraction(pane.entry !== null ? Number(pane.entry.y) + Number(pane.entry.height) : 0) * well.innerHeight)
                        // The app icon, when the rectangle has room for one.
                        readonly property bool roomy: pane.width >= Math.round(14 * tile.unit) && pane.height >= Math.round(14 * tile.unit)
                        readonly property string iconSource: {
                            var address = pane.entry !== null && typeof pane.entry.address === "string" ? pane.entry.address : ""
                            var known = tile.controller.byAddress
                            // Only a canonical address is a key of that map.
                            var record = known && address.indexOf("0x") === 0 ? known[address] : null
                            return record && typeof record.icon === "string" ? record.icon : ""
                        }

                        x: pane.x0 + tile.hair
                        y: pane.y0 + tile.hair
                        width: Math.max(2, pane.x1 - pane.x0 - 2 * tile.hair)
                        height: Math.max(2, pane.y1 - pane.y0 - 2 * tile.hair)
                        radius: Math.min(Math.round(3 * tile.unit), pane.width / 2, pane.height / 2)
                        color: pane.front ? tile.look.accentSoft : tile.look.pane
                        border.width: 1
                        border.color: pane.front ? tile.look.accent : tile.look.paneRim

                        Image {
                            id: paneIcon

                            readonly property int side: Math.round(Math.min(18 * tile.unit, 0.6 * Math.min(pane.width, pane.height)))

                            visible: pane.roomy && pane.iconSource !== ""
                            x: Math.round((pane.width - paneIcon.side) / 2)
                            y: Math.round((pane.height - paneIcon.side) / 2)
                            width: paneIcon.side
                            height: paneIcon.side
                            source: pane.roomy ? pane.iconSource : ""
                            sourceSize.width: 48
                            sourceSize.height: 48
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                        }
                    }
                }
            }

            // The "+" tile: an empty outline where the schematic would be.
            Rectangle {
                visible: tile.fresh
                anchors.fill: parent
                radius: Math.round(8 * tile.unit)
                color: "transparent"
                border.width: 1
                border.color: tile.aimed ? tile.look.accent : tile.look.panelRim
                antialiasing: true

                Glyph {
                    anchors.centerIn: parent
                    kind: "plus"
                    size: Math.round(18 * tile.unit)
                    color: tile.aimed ? tile.look.accent : tile.look.textDim
                }
            }

            // "Move here", over the schematic of the desktop the windows would
            // go to. The "+" tile is too narrow for it and says it with its
            // outline instead.
            Rectangle {
                id: capsule

                x: Math.round((box.width - capsule.width) / 2)
                y: Math.round((box.height - capsule.height) / 2)
                width: Math.round(capsuleText.implicitWidth + 16 * tile.unit)
                height: Math.round(20 * tile.unit)
                radius: capsule.height / 2
                color: tile.look.accent
                opacity: tile.aimed && !tile.fresh ? 1 : 0
                visible: capsule.opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: tile.look.quick; easing.type: Easing.OutCubic } }

                CFText {
                    id: capsuleText

                    anchors.centerIn: parent
                    text: tile.controller.tr("Move here")
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    font.pixelSize: Math.max(10, Math.round(11.5 * tile.unit))
                    font.weight: Font.DemiBold
                    color: tile.look.onAccent
                }
            }
        }

        // The label line: a dot on the desktop in front, the name, the count.
        Item {
            id: line

            readonly property int edge: Math.round(2 * tile.unit)
            readonly property real nameLeft: tile.current ? dot.x + dot.width + Math.round(5 * tile.unit) : line.edge
            readonly property real nameRight: tile.count > 0 ? bubble.x - Math.round(4 * tile.unit) : line.width - line.edge

            x: tile.inner
            y: tile.height - tile.inner - tile.labelHeight
            width: Math.max(0, tile.width - 2 * tile.inner)
            height: tile.labelHeight

            Rectangle {
                id: dot

                visible: tile.current && !tile.fresh
                x: line.edge
                y: Math.round((line.height - dot.height) / 2)
                width: Math.round(6 * tile.unit)
                height: dot.width
                radius: dot.width / 2
                color: tile.look.accent
                antialiasing: true
            }

            // Measures the full name, so a narrow tile can fall back to the
            // number alone instead of cutting the word.
            CFText {
                id: nameProbe

                visible: false
                text: tile.fullName
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: tile.nameSize
                font.weight: tile.current ? Font.DemiBold : Font.Medium
            }

            CFText {
                id: nameText

                visible: !tile.fresh
                x: line.nameLeft
                width: Math.max(0, line.nameRight - line.nameLeft)
                height: line.height
                verticalAlignment: Text.AlignVCenter
                text: nameProbe.implicitWidth > nameText.width + 0.5 ? tile.shortName : tile.fullName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: tile.nameSize
                font.weight: tile.current ? Font.DemiBold : Font.Medium
                color: tile.current ? tile.look.text : tile.look.textDim
            }

            Rectangle {
                id: bubble

                visible: tile.count > 0 && !tile.fresh
                x: line.width - bubble.width
                y: Math.round((line.height - bubble.height) / 2)
                width: Math.max(bubble.height, Math.round(countText.implicitWidth + 10 * tile.unit))
                height: Math.round(18 * tile.unit)
                radius: bubble.height / 2
                color: tile.urgent ? tile.look.urgent : tile.look.control
                antialiasing: true

                CFText {
                    id: countText

                    anchors.centerIn: parent
                    text: String(tile.count)
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    font.pixelSize: tile.smallSize
                    font.weight: Font.Medium
                    color: tile.urgent ? "#ffffff" : tile.look.text
                }
            }

            CFText {
                visible: tile.fresh
                anchors.centerIn: parent
                text: tile.controller.tr("New")
                textFormat: Text.PlainText
                maximumLineCount: 1
                font.pixelSize: tile.nameSize
                font.weight: Font.Medium
                color: tile.aimed ? tile.look.text : tile.look.textDim
            }
        }

        // The outline of the desktop the windows would go to.
        Rectangle {
            id: aim

            anchors.fill: parent
            radius: tile.corner
            color: "transparent"
            border.width: Math.max(1, Math.round(1.5 * tile.unit))
            border.color: tile.look.accent
            opacity: tile.aimed ? 1 : 0
            visible: aim.opacity > 0.01
            antialiasing: true

            Behavior on opacity { NumberAnimation { duration: tile.look.quick; easing.type: Easing.OutCubic } }
        }
    }

    FocusRing {
        shown: tile.selected
        strong: true
        radius: tile.corner
    }

    MouseArea {
        id: area

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: tile.usable ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPositionChanged: function(mouse) {
            if (tile.ws === null) return
            var p = area.mapToItem(null, mouse.x, mouse.y)
            tile.pointing = true
            try {
                tile.controller.hoverStrip(tile.ws.id, p.x, p.y)
            } finally {
                tile.pointing = false
            }
        }
        onExited: tile.controller.hoverStrip(0, 0, 0)
        onClicked: {
            if (tile.ws === null) return
            if (tile.controller.picking !== null) tile.controller.commitPick(tile.ws)
            else tile.controller.activateWorkspace(tile.ws)
        }
    }
}
